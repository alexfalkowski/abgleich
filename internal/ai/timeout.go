package ai

import (
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/time"
)

const defaultInferenceTimeout = time.Minute

// InferenceTimeout caps inference at one minute and reserves at least half
// the remaining job time for rechecks and publication.
func InferenceTimeout(ctx context.Context) time.Duration {
	return min(defaultInferenceTimeout, scheduler.HalfRemainingTime(ctx, defaultInferenceTimeout))
}
