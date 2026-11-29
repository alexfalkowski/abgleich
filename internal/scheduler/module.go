package scheduler

import "github.com/alexfalkowski/go-signal/v2"

// Module provides the shared scheduler and connects it to startup and shutdown.
var Module = signal.Module(signal.Constructor(NewScheduler), signal.Register(register))

func register(lc signal.Lifecycle, scheduler *Scheduler) {
	lc.Append(signal.Hook{
		OnStart: scheduler.Start,
		OnStop:  scheduler.Stop,
	})
}
