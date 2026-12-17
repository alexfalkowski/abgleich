package scheduler

import "github.com/alexfalkowski/go-signal/v2"

// Register connects the scheduler's Start and Stop methods to the service lifecycle.
func Register(lc signal.Lifecycle, scheduler *Scheduler) {
	lc.Append(signal.Hook{
		OnStart: scheduler.Start,
		OnStop:  scheduler.Stop,
	})
}
