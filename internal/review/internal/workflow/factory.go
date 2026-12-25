package workflow

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/review/internal/threads"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-signal/v2"
	"github.com/alexfalkowski/go-sync"
)

var _ commands.ProgressHandler = (*Factory)(nil)

// FactoryParams supplies the dependencies shared by independent review commands.
type FactoryParams struct {
	// In marks this struct as an injected dependency group.
	signal.In

	// GitHub provides repository access and authenticated review publication.
	GitHub github.Service

	// Providers resolves the connection selected by each review feature.
	Providers *ai.Registry

	// Sources supplies credential-free dependency and language reference access.
	Sources *sources.Registry

	// Authorizer rechecks human command identity and current write permission.
	Authorizer *commands.Authorizer
}

// NewFactory binds shared review dependencies and creates their publication gate.
// Construction performs no remote calls; a missing provider is rejected only
// when an enabled feature requests a command.
func NewFactory(params FactoryParams) *Factory {
	return &Factory{
		providers:   params.Providers,
		sources:     params.Sources,
		admission:   admission{consent: consent{github: params.GitHub, authorizer: params.Authorizer}},
		publication: sync.NewWorker(1),
	}
}

// Factory constructs independent review commands and dispatches aggregate requests.
// Commands from one factory serialize final verdict checks and publication
// within the worker process. Construct all commands before serving requests.
type Factory struct {
	providers   *ai.Registry
	sources     *sources.Registry
	admission   admission
	publication *sync.Worker
	commands    []*Command
}

// NewCommand constructs an enabled review with its own bounded queue.
// A missing or unknown provider returns an error without remote calls.
// Successful construction includes the command in aggregate review requests.
func (f *Factory) NewCommand(profile ReviewProfile) (*Command, error) {
	provider, err := f.providers.Select(profile.Provider)
	if err != nil {
		return nil, errors.Prefix(profile.Name, err)
	}

	command := &Command{
		github:      f.admission.consent.github,
		provider:    provider,
		sources:     f.sources,
		publication: f.publication,
		queue:       commands.NewQueue[reviewKey](),
		admission:   &f.admission,
		consent:     f.admission.consent,
		profile:     profile,
		threads:     threads.NewReconciler(f.admission.consent.github, profile.Name),
	}
	f.commands = append(f.commands, command)
	return command, nil
}

// Handle queues every configured review using the original comment as consent.
// Initial consent and PR eligibility are shared within this delivery; each job
// independently rechecks them before source access and publication.
// A pending review requested by a different comment declines the entire request.
func (f *Factory) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	return f.admission.handle(ctx, event, ReviewCommand, f.commands)
}

// Progress includes individual and aggregate requests across all enabled features.
// Match the PR even when a new revision is awaiting the next workflow recheck.
func (f *Factory) Progress(pullID string) []commands.Progress {
	f.admission.mutex.Lock()
	defer f.admission.mutex.Unlock()

	var reviews []commands.Progress
	for _, feature := range f.commands {
		pending, ok := feature.queue.PendingFunc(func(key reviewKey) bool {
			return key.pullID == pullID
		})
		if !ok {
			continue
		}

		var stage string
		if strings.IsEmpty(pending.Stage) {
			stage = "Queued"
		} else {
			stage = pending.Stage
		}

		reviews = append(reviews, commands.Progress{
			Title:     feature.profile.Title,
			Stage:     stage,
			QueuedAt:  pending.QueuedAt,
			RequestID: pending.Key.commentID,
		})
	}
	return reviews
}
