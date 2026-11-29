package automerge

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module provides Dependabot, label, and rebase strategies in precedence order,
// connects the coordinator, and registers its sweep and command before startup.
var Module = signal.Module(
	signal.Constructor(NewReconciler, NewCommand, NewCoordinator),
	signal.Register(registerCoordinator),
	signal.Register(RegisterJob, RegisterCommand),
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
