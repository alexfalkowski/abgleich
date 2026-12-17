package workflow

import (
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
)

const staleRevisionReason = "The pull request revision changed. Any findings for the previous revision were discarded."

type staleReview struct {
	// Title names the review in the reply heading and request link.
	Title string

	// Command is the /ab suffix for requesting a fresh review of this type.
	Command string

	// Reason explains why the review stopped.
	Reason string

	// HeadSHA records the pull request head commit captured for the review.
	HeadSHA string

	// BaseSHA records the pull request base commit captured for the review.
	BaseSHA string

	// RequestID identifies the authorizing comment linked from the reply.
	RequestID int64
}

func (c *Command) publish(ctx context.Context, task *reviewTask, body string) error {
	current, comments, err := c.consent.authorize(ctx, task)
	if err != nil {
		return err
	}
	if current == nil {
		return c.publishCancellation(ctx, task)
	}

	if c.consent.revisionChanged(task, current) {
		body, err = c.staleMessage(task, staleRevisionReason)
		if err != nil {
			return err
		}
	}

	exists, _, err := c.history(current).Read(ctx, comments)
	if err != nil || exists {
		return err
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	return c.github.AddComment(ctx, current.repository, current.request.GetNumber(), body)
}

// Cancellation feedback requires fresh consent, but permits closed and draft PRs.
// Source submission and review publication keep their stricter eligibility checks.
func (c *Command) publishCancellation(ctx context.Context, task *reviewTask) error {
	current, comments, err := c.consent.authorizeCancellation(ctx, task)
	if err != nil || current == nil {
		return err
	}

	body := c.cancellationMessage(current)
	if strings.IsEmpty(body) {
		return nil
	}

	exists, _, err := c.history(current).Read(ctx, comments)
	if err != nil || exists {
		return err
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	return c.github.AddComment(ctx, current.repository, current.request.GetNumber(), body)
}

func (c *Command) publishStaleReview(ctx context.Context, task *reviewTask, reason string) error {
	body, err := c.staleMessage(task, reason)
	if err != nil {
		return err
	}
	return c.publish(ctx, task, body)
}

func (c *Command) staleMessage(task *reviewTask, reason string) (string, error) {
	return markdown.Render(reviewTemplates, "stale.md.tmpl", staleReview{
		Title: c.profile.Title, Command: ReviewCommandName(c.profile.Name), Reason: reason,
		HeadSHA: task.request.GetHead().GetSHA(), BaseSHA: task.request.GetBase().GetSHA(),
		RequestID: task.comment.GetID(),
	})
}

func (c *Command) cancellationMessage(task *reviewTask) string {
	pull := task.request

	var reason string
	switch {
	case pull.GetState() == github.PullClosed && pull.GetMerged():
		reason = "the pull request was merged"
	case pull.GetState() == github.PullClosed:
		reason = "the pull request was closed"
	case pull.GetState() == github.PullOpen && pull.GetDraft():
		reason = "the pull request became a draft"
	default:
		return strings.Empty
	}

	return fmt.Sprintf("⏹️ %s canceled because %s. Request: [original request](#issuecomment-%d).", c.profile.Title, reason, task.comment.GetID())
}

// reportBusy replies using the task and discussion from a fresh consent check.
func (c *Command) reportBusy(ctx context.Context, task *reviewTask, comments []*github.IssueComment) error {
	body := fmt.Sprintf("⏳ %s is already queued or running for this pull request. Retry `/ab %s` after it finishes. [Request](#issuecomment-%d).",
		c.profile.Title, task.command, task.comment.GetID())
	reply := c.github.LatestAppComment(comments, func(candidate string) bool {
		return candidate == body
	})
	if reply != nil {
		return commands.ErrInProgress
	}
	err := c.github.AddComment(ctx, task.repository, task.request.GetNumber(), body)
	return errors.Join(commands.ErrInProgress, err)
}
