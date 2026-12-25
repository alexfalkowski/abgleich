package automerge

import (
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/telemetry/logger"
	"github.com/alexfalkowski/go-service/v4/telemetry/tracer"
)

// NewTracer obtains the automerge tracer from go-service's global provider.
func NewTracer() Tracer {
	return tracer.GetProvider().Tracer("github.com/alexfalkowski/abgleich/automerge")
}

// Tracer distinguishes the automerge tracer from the scheduler tracer in go-signal.
type Tracer tracer.Tracer

type telemetryReconciler struct {
	// Reconciler handles scheduled sweeps under the scheduler's trace.
	*Reconciler
	tracer Tracer
	logger *logger.Logger
}

// ReconcileRepository traces a queued check independently of the webhook request.
func (r *telemetryReconciler) ReconcileRepository(ctx context.Context, repository string) error {
	ctx, span := r.tracer.Start(ctx, "automerge.event", tracer.WithNewRoot())
	defer span.End()

	ctx, operation := r.logger.Start(ctx, "automerge event finished")
	defer operation.End()
	logger.Add(ctx, logger.String("repository", repository))

	err := r.Reconciler.ReconcileRepository(ctx, repository)
	if err == nil {
		err = context.Cause(ctx)
	}

	if err != nil {
		span.SetStatus(tracer.StatusCodeError, "background check failed")
		operation.EndWithError(err)
	}

	return err
}
