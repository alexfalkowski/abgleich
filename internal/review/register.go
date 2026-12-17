package review

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/code"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/review/internal/workflow"
	"github.com/alexfalkowski/abgleich/internal/review/security"
	"github.com/alexfalkowski/abgleich/internal/review/test"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-signal/v2"
)

// RegisterParams supplies configuration and shared worker dependencies for Register.
type RegisterParams struct {
	// GitHub provides repository access and authenticated review publication.
	GitHub github.Service

	// Lifecycle closes source client pools during shutdown.
	Lifecycle signal.Lifecycle

	// Config enables reviews and supplies their model, schedule, and source settings.
	Config *Config

	// FS resolves configured TLS sources for review source clients.
	FS *os.FS

	// Providers resolves each enabled review's configured model provider.
	Providers *ai.Registry

	// Authorizer rechecks human command identity and current write permission.
	Authorizer *commands.Authorizer

	// Dispatcher receives the three individual commands and the aggregate command.
	Dispatcher *commands.Dispatcher

	// Scheduler receives one queue-triggered job for each enabled feature.
	Scheduler *scheduler.Scheduler
}

// Register assembles review sources and registers the individual and aggregate
// commands before startup. Call once per worker so all reviews share a
// publication gate. Supply validated configuration when reviews are enabled.
// A nil config registers disabled handlers without jobs. Treat registration
// errors as startup failures.
func Register(params RegisterParams) error {
	registry, err := sources.NewDefaultRegistry(params.Lifecycle, sourceConfig(params.Config), params.FS)
	if err != nil {
		return err
	}

	factory := workflow.NewFactory(workflow.FactoryParams{
		GitHub: params.GitHub, Providers: params.Providers, Sources: registry, Authorizer: params.Authorizer,
	})

	codeCommand, err := code.NewCommand(code.CommandParams{Config: codeConfig(params.Config), Workflow: factory})
	if err != nil {
		return err
	}

	securityCommand, err := security.NewCommand(security.CommandParams{Config: securityConfig(params.Config), Workflow: factory})
	if err != nil {
		return err
	}

	testCommand, err := test.NewCommand(test.CommandParams{Config: testConfig(params.Config), Workflow: factory})
	if err != nil {
		return err
	}

	if err := code.Register(params.Dispatcher, params.Scheduler, codeCommand); err != nil {
		return err
	}

	if err := security.Register(params.Dispatcher, params.Scheduler, securityCommand); err != nil {
		return err
	}

	if err := test.Register(params.Dispatcher, params.Scheduler, testCommand); err != nil {
		return err
	}

	return registerAggregate(params.Dispatcher, factory)
}

func registerAggregate(dispatcher *commands.Dispatcher, factory *workflow.Factory) error {
	return dispatcher.RegisterConcurrent(workflow.ReviewCommand, factory)
}
