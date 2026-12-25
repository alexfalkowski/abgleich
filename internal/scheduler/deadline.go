package scheduler

import (
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/time"
)

// HalfRemainingTime reserves the other half of the job deadline for later work.
// It returns fallback when the context has no deadline.
func HalfRemainingTime(ctx context.Context, fallback time.Duration) time.Duration {
	if deadline, ok := ctx.Deadline(); ok {
		return time.Until(deadline) / 2
	}
	return fallback
}
