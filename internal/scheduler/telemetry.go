package scheduler

import (
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-service/v3/telemetry/tracer"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/alexfalkowski/go-sync"
)

// NewTracer obtains the scheduler tracer from go-service's global provider.
func NewTracer() Tracer {
	return tracer.GetProvider().Tracer("github.com/alexfalkowski/abgleich/scheduler")
}

// Tracer distinguishes the scheduler tracer from feature tracers in go-signal.
type Tracer tracer.Tracer

func (s *Scheduler) telemetryHandler(job *Job, handler sync.Handler, trigger string) sync.Handler {
	name := strings.Concat("job.", job.name, ".", trigger)

	return func(ctx context.Context) error {
		ctx, span := s.tracer.Start(ctx, name, tracer.WithNewRoot())
		defer span.End()

		const outcome = "job finished"
		ctx, operation := s.logger.Start(ctx, outcome)
		defer operation.End()
		logger.Add(ctx, logger.String("job", job.name), logger.String("trigger", trigger))

		started := time.Now()
		err := handler(ctx)
		if err == nil {
			err = context.Cause(ctx)
		}

		duration := time.Since(started)
		interval := job.config.GetInterval()
		overrun := duration > interval

		message := logger.NewMessage(outcome, err)
		level := message.Level()
		if err != nil {
			span.SetStatus(tracer.StatusCodeError, "background check failed")
		} else if overrun {
			level = logger.LevelWarn
		}

		s.logger.LogOutcome(ctx, level, message, logger.String("duration", duration.String()),
			logger.String("interval", interval.String()), logger.Bool("overrun", overrun))

		return err
	}
}
