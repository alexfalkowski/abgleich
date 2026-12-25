package review

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/review/internal/workflow"
)

// Register adds /ab review for all enabled commands built by the shared factory.
// Each feature module registers its own command and job.
func Register(dispatcher *commands.Dispatcher, factory *workflow.Factory) error {
	return dispatcher.RegisterConcurrent(workflow.ReviewCommand, factory)
}
