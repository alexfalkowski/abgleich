package scheduler

import (
	"fmt"
	"strconv"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-sync"
)

const (
	triggerSchedule = "schedule"
	triggerQueue    = "queue"
)

// Notification is a zero-size signal for background work and lifecycle events.
type Notification struct{}

// TriggeredHandler supplies scheduled and queue processing for one job.
// Both processing methods must observe cancellation and return complete outcomes;
// the scheduler prevents them from overlapping.
type TriggeredHandler interface {
	// Process handles startup and scheduled runs within the job timeout.
	Process(ctx context.Context) error

	// ProcessQueue drains pending work after a Ready notification, with a fresh
	// job timeout starting when execution begins.
	ProcessQueue(ctx context.Context) error

	// Ready returns a stable channel that coalesces pending-work notifications.
	// The channel must remain open for the scheduler's lifetime.
	Ready() <-chan Notification
}

// NewScheduler uses the tracer from [NewTracer] for scheduled and queued runs.
// Feature packages register their jobs before the application starts.
func NewScheduler(log *logger.Logger, tracer Tracer) *Scheduler {
	return &Scheduler{logger: log, tracer: tracer}
}

// Scheduler runs registered jobs independently and coordinates their lifecycle.
// Registration must finish before Start; call Start and Stop once through the
// service lifecycle.
type Scheduler struct {
	tracer Tracer
	logger *logger.Logger
	jobs   []*Job
}

// Register adds a job with its own schedule and handler. Names must be unique;
// a duplicate wraps [ErrJobRegistered] with the name and leaves the existing job intact. Register
// before Start. The handler must observe cancellation and return its full outcome.
// Each run starts a new trace. Routine success logs follow its sampling decision.
// A nil configuration uses the default interval and timeout.
func (s *Scheduler) Register(name string, cfg Schedule, handler sync.Handler) error {
	return s.register(NewJob(name, cfg, handler))
}

// RegisterTriggered adds one job with scheduled and queue processing supplied by
// handler. It follows Register's naming, configuration, logging, and startup rules.
// Notifications coalesce while either method runs and request a later queue pass.
// Both methods share the job timeout, overlap protection, and shutdown.
func (s *Scheduler) RegisterTriggered(name string, cfg Schedule, handler TriggeredHandler) error {
	job := NewJob(name, cfg, handler.Process)
	job.triggered = handler.ProcessQueue
	job.ready = handler.Ready()

	return s.register(job)
}

// Start begins each job immediately and schedules subsequent runs. Jobs do not
// block one another, and each job skips starts while its previous run is active.
func (s *Scheduler) Start(ctx context.Context) error {
	for _, job := range s.jobs {
		if err := job.Start(ctx); err != nil {
			return errors.Prefix(strings.Concat("scheduler: start job ", strconv.Quote(job.name)), err)
		}
	}

	return nil
}

// Stop cancels every job before waiting concurrently for active work. It waits
// until all jobs finish or ctx expires, returning joined failures identified by job name.
// Start must precede Stop.
func (s *Scheduler) Stop(ctx context.Context) error {
	// Cancel all jobs first so a slow handler cannot delay another job's cancellation.
	for _, job := range s.jobs {
		job.cancel()
	}

	group := sync.ErrorsGroup{}

	for _, job := range s.jobs {
		group.Go(func() error {
			if err := job.Stop(ctx); err != nil {
				return errors.Prefix(strings.Concat("scheduler: stop job ", strconv.Quote(job.name)), err)
			}

			return nil
		})
	}

	return group.Wait()
}

func (s *Scheduler) register(job *Job) error {
	for _, existing := range s.jobs {
		if existing.name == job.name {
			return fmt.Errorf("%w: %s", ErrJobRegistered, job.name)
		}
	}

	job.handler = s.telemetryHandler(job, job.handler, triggerSchedule)
	if job.triggered != nil {
		job.triggered = s.telemetryHandler(job, job.triggered, triggerQueue)
	}

	s.jobs = append(s.jobs, job)

	return nil
}
