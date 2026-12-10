package http

import (
	"github.com/alexfalkowski/abgleich/internal/automerge"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/pr"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/status"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-signal/v2"
)

// HandlerParams supplies webhook verification, delivery routing, and logging dependencies.
type HandlerParams struct {
	// In marks this struct as an injected dependency group.
	signal.In

	// Webhook verifies signed deliveries; nil disables handler construction.
	Webhook *github.Webhook

	// Commands routes authorized comment commands and supplies reaction feedback.
	Commands *commands.Dispatcher

	// PullRequests dispatches verified pull request events to registered handlers.
	PullRequests *pr.Dispatcher

	// Automerge queues repository notifications without waiting for remote reconciliation.
	Automerge *automerge.Coordinator

	// Logger records delivery processing failures.
	Logger *logger.Logger
}

// NewHandler keeps verification and command execution within each delivery's deadline.
// It returns nil when webhook deliveries are disabled.
func NewHandler(params HandlerParams) *Handler {
	if params.Webhook == nil {
		return nil
	}

	return &Handler{
		webhook: params.Webhook, commands: params.Commands, automerge: params.Automerge,
		logger: params.Logger, pullRequests: params.PullRequests,
	}
}

// Handler verifies GitHub deliveries before dispatching comments or queueing
// repository checks. Ignored, queued, and completed deliveries return HTTP 204.
type Handler struct {
	webhook      *github.Webhook
	commands     *commands.Dispatcher
	pullRequests *pr.Dispatcher
	automerge    *automerge.Coordinator
	logger       *logger.Logger
}

// ServeHTTP bounds processing by the webhook budget. The shared HTTP transport
// enforces request body limits before this handler runs.
func (h *Handler) ServeHTTP(res http.ResponseWriter, req *http.Request) {
	ctx, cancel := context.WithTimeout(req.Context(), h.webhook.GetTimeout())
	defer cancel()

	event, err := h.webhook.Read(req)
	if errors.Is(err, github.ErrIgnoredDelivery) {
		res.WriteHeader(http.StatusNoContent)
		return
	}

	if err != nil {
		h.writeError(req.Context(), res, err)
		return
	}

	if err := h.handle(ctx, event); err != nil {
		h.writeError(req.Context(), res, err)
		return
	}

	res.WriteHeader(http.StatusNoContent)
}

func (h *Handler) handle(ctx context.Context, delivery *github.Delivery) error {
	// Queue reconciliation before the synchronous handlers make GitHub calls.
	if delivery.Repository != "" {
		h.automerge.Enqueue(delivery.Repository)
	}

	switch {
	case delivery.Comment != nil:
		return h.commands.Handle(ctx, delivery.Comment)

	case delivery.PullRequest != nil:
		return h.pullRequests.Handle(ctx, delivery.PullRequest)

	default:
		return nil
	}
}

func (h *Handler) writeError(ctx context.Context, res http.ResponseWriter, err error) {
	h.logger.Error("github webhook failed", "error", err)

	_ = status.WriteError(ctx, res, h.error(err))
}
