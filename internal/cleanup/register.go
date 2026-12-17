package cleanup

import "github.com/alexfalkowski/abgleich/internal/scheduler"

// RegisterJob adds the independent cleanup sweep before startup. A nil
// reconciler represents disabled cleanup and leaves the schedule unmodified.
func RegisterJob(schedules *scheduler.Scheduler, reconciler *Reconciler) error {
	if reconciler == nil {
		return nil
	}

	return schedules.Register("cleanup", reconciler.config, reconciler.Reconcile)
}
