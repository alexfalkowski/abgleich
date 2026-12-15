package review

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/review/code"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/review/internal/workflow"
	"github.com/alexfalkowski/abgleich/internal/review/security"
	"github.com/alexfalkowski/abgleich/internal/review/test"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module composes optional review commands, their aggregate, and shared source access.
// Each feature registers its own handler and independently scheduled queue.
var Module = signal.Module(
	signal.Constructor(codeConfig, securityConfig, testConfig, sourceConfig),
	sources.Module,
	workflow.Module,
	code.Module,
	security.Module,
	test.Module,
	signal.Register(registerAggregate),
)

func registerAggregate(dispatcher *commands.Dispatcher, factory *workflow.Factory) error {
	return dispatcher.RegisterConcurrent(workflow.ReviewCommand, factory)
}
