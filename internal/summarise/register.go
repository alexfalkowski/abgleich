package summarise

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
)

// RegisterCommand adds the serial /ab summarise handler before serving
// deliveries. A nil command registers the disabled handler for rejection feedback.
func RegisterCommand(dispatcher *commands.Dispatcher, command *Command) error {
	return dispatcher.RegisterSerial(summaryCommand, command)
}

// RegisterJob adds the independent summary queue job before startup. A nil
// command represents disabled summaries and leaves the schedule unmodified.
func RegisterJob(schedules *scheduler.Scheduler, command *Command) error {
	if command == nil {
		return nil
	}

	return schedules.Register(summaryCommand, command.config, command.queue.Process)
}
