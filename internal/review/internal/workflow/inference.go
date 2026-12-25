package workflow

import (
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/alexfalkowski/go-service/v4/transport/retry"
)

const (
	reviewRetryDelay    = time.Second
	maxReviewRetryAfter = time.Minute
)

var errReviewStopped = errors.New("review: no further processing is required")

type staleReviewError string

func (e staleReviewError) Error() string {
	return string(e)
}

func (c *Command) generateReview(ctx context.Context, task *reviewTask, review *reviewEvidence, paths []string, budget *provider.Budget) (*ai.Completion, error) {
	inferenceTimeout := scheduler.HalfRemainingTime(ctx, time.Minute)

	for _, file := range review.Files {
		paths = append(paths, file.GetFilename())
	}

	providers := c.sources.Select(paths)
	followup := review.followup != nil

	return c.provider.Generate(ctx, ai.Prompt{
		Task:         c.profile.Name,
		Model:        c.profile.Model,
		Effort:       c.profile.Effort,
		Instructions: reviewInstructions(c.profile.Instructions, providers, review.followup),
		Input:        review.input,
		Tools: review.source.Tools(providers, budget, followup, func(ctx context.Context) error {
			return c.guard(ctx, task, nil)
		}),
		BeforeRequest: func(ctx context.Context) error {
			return c.guard(ctx, task, review)
		},
		Timeout: inferenceTimeout,
	})
}

func (c *Command) generationFailed(ctx context.Context, task *reviewTask, attempt int, err error) (time.Duration, error) {
	if errors.Is(err, errReviewStopped) {
		return 0, nil
	}
	if stale, ok := errors.AsType[staleReviewError](err); ok {
		return 0, task.processingError("publication", c.publishStaleReview(ctx, task, stale.Error()))
	}
	if failure, ok := errors.AsType[*ai.GenerationError](err); ok && attempt == 1 && ctx.Err() == nil &&
		failure.Retryable && failure.RetryAfter <= maxReviewRetryAfter {
		backoff := retry.WithJitterPercent(20, retry.NewBackoff("constant", reviewRetryDelay))
		wait, _ := backoff(0)
		delay := failure.RetryAfter + time.Duration(wait)
		return delay, task.processingError(stageGeneration.String(), fmt.Errorf("retry scheduled in %s: %w", delay, err))
	}
	return 0, task.processingError(stageGeneration.String(), c.reportFailure(ctx, task, stageGeneration, err))
}
