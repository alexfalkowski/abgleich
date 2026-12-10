package pr

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
)

// Kind identifies a pull-request event that the worker handles.
type Kind string

// Ready marks the transition from draft to ready for review.
const Ready Kind = "pull_request.ready"

// Handler reacts to an event within the delivery's deadline. Treat the event as read-only.
type Handler func(context.Context, *github.PullRequestEvent) error

// NewDispatcher constructs a dispatcher with no registered handlers.
func NewDispatcher() *Dispatcher {
	return &Dispatcher{
		kinds:    map[string]Kind{"ready_for_review": Ready},
		handlers: make(map[Kind][]Handler),
	}
}

// Dispatcher calls the handlers for each event kind in registration order.
type Dispatcher struct {
	kinds    map[string]Kind
	handlers map[Kind][]Handler
}

// Register adds a handler for kind. Call it before the worker starts accepting deliveries.
func (d *Dispatcher) Register(kind Kind, handler Handler) {
	d.handlers[kind] = append(d.handlers[kind], handler)
}

// Handle routes a verified pull-request event and returns the handlers' errors.
func (d *Dispatcher) Handle(ctx context.Context, event *github.PullRequestEvent) error {
	kind, ok := d.kinds[event.GetAction()]
	if !ok {
		return nil
	}

	var failures error
	for _, handler := range d.handlers[kind] {
		failures = errors.Join(failures, handler(ctx, event))
	}
	return failures
}
