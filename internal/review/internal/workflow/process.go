package workflow

import (
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/review/internal/assessment"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/time"
)

// Ready signals accepted manual work for this command's existing job.
func (c *Command) Ready() <-chan scheduler.Notification {
	return c.queue.Ready()
}

// ProcessQueue drains manual requests without discovering repositories or
// maintaining review threads. It shares the scheduled job's timeout and exclusion.
func (c *Command) ProcessQueue(ctx context.Context) error {
	return c.queue.Process(ctx)
}

// Process drains this command's queue, then maintains its outdated threads
// within the remaining job budget, preserving failures from both operations.
// The caller provides the job deadline and prevents overlapping Process calls.
func (c *Command) Process(ctx context.Context) error {
	failures := c.queue.Process(ctx)
	if err := ctx.Err(); err != nil {
		return errors.Join(failures, err)
	}

	return errors.Join(failures, c.threads.Reconcile(ctx))
}

func (c *Command) process(ctx context.Context, task *reviewTask, attempt int, budget *provider.Budget) (time.Duration, error) {
	key := task.key()
	c.queue.SetStage(key, "Collecting source files")

	current, reviews, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return 0, task.processingError("request recheck", err)
	}

	review, err := c.collectEvidence(ctx, current, reviews)
	if err != nil {
		return 0, task.processingError(stageSource.String(), c.reportFailure(ctx, current, stageSource, err))
	}

	paths, err := review.source.Files(ctx)
	if err != nil {
		return 0, task.processingError(stageSource.String(), c.reportFailure(ctx, current, stageSource, err))
	}

	c.queue.SetStage(key, "Analysing changes")
	completion, err := c.generateReview(ctx, current, review, paths, budget)
	if err != nil {
		delay, err := c.generationFailed(ctx, current, attempt, err)
		if delay > 0 {
			c.queue.SetStage(key, "Waiting to retry")
		}
		return delay, err
	}
	if err := ctx.Err(); err != nil {
		return 0, task.processingError(stageGeneration.String(), err)
	}

	if attempt > 1 {
		// Failed conversations have no complete usage record for the request.
		completion.Usage = nil
	}

	draft, err := assessment.NewDraft(assessment.Input{
		Completion: completion, Source: review.source.Report(), Followup: review.followup,
		Files: review.Files,
		Title: c.profile.Title, HeadSHA: review.HeadSHA, BaseSHA: review.BaseSHA,
		Marker: c.history(current).ResultMarker(), RequestID: current.comment.GetID(),
	})
	if err != nil {
		return 0, task.processingError(stageResult.String(), c.reportFailure(ctx, current, stageResult, err))
	}

	c.queue.SetStage(key, "Publishing review")
	return 0, task.processingError("publication", c.publishReview(ctx, current, draft, review))
}

func (t *reviewTask) processingError(stage string, err error) error {
	if err == nil {
		return nil
	}

	return fmt.Errorf("%s for %q pull request #%d (comment %d): %w",
		stage, t.repository.GetFullName(), t.request.GetNumber(), t.comment.GetID(), err)
}
