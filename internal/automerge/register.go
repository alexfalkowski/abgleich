package automerge

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-signal/v2"
)

// RegisterJob adds the automerge sweep using the coordinator's schedule.
// Start the coordinator before the scheduler and stop it after the scheduler.
func RegisterJob(schedules *scheduler.Scheduler, coordinator *Coordinator) error {
	return schedules.Register(autoMergeCommand, coordinator.config, coordinator.Reconcile)
}

// RegisterCommand adds the serial /ab automerge handler before serving deliveries.
func RegisterCommand(dispatcher *commands.Dispatcher, command *Command) error {
	return dispatcher.RegisterSerial(autoMergeCommand, command)
}

func registerCoordinator(lc signal.Lifecycle, coordinator *Coordinator) {
	lc.Append(signal.Hook{
		OnStart: coordinator.Start,
		OnStop:  coordinator.Stop,
	})
}
