package doc

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/review/internal/workflow"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
)

// Register adds the concurrent documentation review handler and its independent,
// queue-triggered job before startup. A nil command only registers the
// disabled handler for rejection feedback.
func Register(dispatcher *commands.Dispatcher, schedules *scheduler.Scheduler, command *Command) error {
	if err := dispatcher.RegisterConcurrent(workflow.ReviewCommandName(reviewName), command); err != nil {
		return err
	}
	if command == nil {
		return nil
	}

	return schedules.RegisterTriggered(reviewName, command.config, command)
}
