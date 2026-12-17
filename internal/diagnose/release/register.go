package release

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
)

// RegisterCommand registers the exact command name, including a disabled
// handler for rejection feedback when release diagnosis is omitted.
func RegisterCommand(dispatcher *commands.Dispatcher, command *Command) error {
	return dispatcher.RegisterSerial(commandName, command)
}

// RegisterJob schedules diagnosis when configured.
func RegisterJob(schedules *scheduler.Scheduler, command *Command) error {
	if command == nil {
		return nil
	}
	return schedules.Register(commandName, command.config, command.queue.Process)
}
