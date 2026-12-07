package summarise

import (
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/time"
)

const (
	staleMessage   = "🔄 The pull request revision changed. Post a new /ab summarise request."
	failureMessage = "❌ Summary failed. Post a new /ab summarise request after recovery."
)

const (
	summaryOutputTokens = 2048

	// inferenceTimeoutDivisor limits inference to half the remaining job time,
	// leaving time for final checks and publication.
	inferenceTimeoutDivisor = 2
)

func (c *Command) process(ctx context.Context, task *summaryTask) error {
	current, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return task.processingError("request recheck", err)
	}

	input, files, err := c.context(ctx, current)
	if err != nil {
		return task.processingError("source collection", c.reportFailure(ctx, task, err))
	}

	if current, err := c.recheck(ctx, task); err != nil || current == nil {
		return task.processingError("request recheck", err)
	}

	inferenceTimeout := time.Minute
	if deadline, ok := ctx.Deadline(); ok {
		inferenceTimeout = min(inferenceTimeout, time.Until(deadline)/inferenceTimeoutDivisor)
	}

	completion, err := c.provider.Generate(ctx, ai.Prompt{
		Task:            summaryCommand,
		Model:           c.config.Model,
		Effort:          c.config.Effort,
		Instructions:    instructions,
		Input:           input,
		MaxOutputTokens: summaryOutputTokens,
		Timeout:         inferenceTimeout,
	})
	if err != nil {
		return task.processingError("AI generation", c.reportFailure(ctx, task, err))
	}

	if err := ctx.Err(); err != nil {
		return task.processingError("result rendering", err)
	}

	body, err := reply(task, completion, files)
	if err != nil {
		return task.processingError("result rendering", err)
	}

	return task.processingError("publication", c.publish(ctx, task, body))
}

func (t *summaryTask) processingError(stage string, err error) error {
	if err == nil {
		return nil
	}

	return fmt.Errorf("%s for %q pull request #%d (comment %d): %w",
		stage, t.repository.GetFullName(), t.pullRequest.GetNumber(), t.commandComment.GetID(), err)
}

// recheck refreshes authorization and skips existing summaries. A changed
// revision publishes a request to start again and returns no task to process.
func (c *Command) recheck(ctx context.Context, task *summaryTask) (*summaryTask, error) {
	current, err := c.authorize(ctx, task)
	if err != nil || current == nil {
		return nil, err
	}

	if c.revisionChanged(task, current) {
		return nil, c.publish(ctx, task, staleMessage)
	}

	if exists, err := c.hasSummary(ctx, current); err != nil || exists {
		return nil, err
	}

	return current, nil
}

func (c *Command) publish(ctx context.Context, task *summaryTask, body string) error {
	current, err := c.authorize(ctx, task)
	if err != nil || current == nil {
		return err
	}

	if c.revisionChanged(task, current) {
		body = staleMessage
	}

	if exists, err := c.hasSummary(ctx, current); err != nil || exists {
		return err
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	return c.github.AddComment(ctx, current.repository, current.pullRequest.GetNumber(), body)
}

// reportFailure preserves the operation error and skips feedback after cancellation.
func (c *Command) reportFailure(ctx context.Context, task *summaryTask, err error) error {
	if ctx.Err() != nil {
		return err
	}

	return errors.Join(err, c.publish(ctx, task, failureMessage))
}
