package automerge

import (
	"github.com/alexfalkowski/abgleich/internal/automerge/internal/strategy"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/time"
)

const autoMergeCommand = "automerge"

var _ commands.Handler = (*Command)(nil)

// NewCommand constructs the automerge comment command's authorization and action.
func NewCommand(service github.Service, authorizer *commands.Authorizer) *Command {
	return &Command{github: service, authorizer: authorizer}
}

// Command requests the automerge label and leaves merge decisions to scheduled
// reconciliation. Remote PR history handles stale requests across restarts.
type Command struct {
	github     github.Service
	authorizer *commands.Authorizer
}

// Handle re-reads the comment, permissions, and PR state before requesting a
// label. It accepts requests even when automation is already enabled. The shared
// dispatcher owns command selection, installation validation, and feedback.
func (c *Command) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	repo, err := c.github.GetRepository(ctx, event.GetRepo())
	if err != nil {
		return err
	}

	pull, err := c.github.GetPullRequest(ctx, repo, event.GetIssue().GetNumber())
	if err != nil {
		return err
	}

	if !c.eligibleForCommand(repo, pull) {
		return commands.ErrDeclined
	}

	comment, err := c.authorizer.Authorize(ctx, autoMergeCommand, repo, pull.GetNumber(), event.GetComment())
	if err != nil {
		return err
	}
	if comment == nil {
		return commands.ErrDeclined
	}

	if automationAlreadyRequested(pull) {
		return nil
	}

	events, err := c.github.ListPullRequestAutomationEvents(ctx, pull)
	if err != nil {
		return err
	}

	if !commandAuthorizesAutoMerge(events, comment.GetCreatedAt().Time) {
		return commands.ErrDeclined
	}

	return c.addLabel(ctx, repo, pull, comment)
}

func (c *Command) addLabel(ctx context.Context, repo *github.Repository, pull *github.PullRequest, comment *github.IssueComment) error {
	currentRepo, err := c.github.GetRepository(ctx, repo)
	if err != nil {
		return err
	}

	current, err := c.github.GetPullRequest(ctx, currentRepo, pull.GetNumber())
	if err != nil {
		return err
	}

	if !c.eligibleForCommand(currentRepo, current) {
		return commands.ErrDeclined
	}

	if !c.github.IsSamePullRequest(current, pull) {
		return commands.ErrPullRequestChanged
	}

	if automationAlreadyRequested(current) {
		return nil
	}

	currentComment, err := c.authorizer.Authorize(ctx, autoMergeCommand, currentRepo, current.GetNumber(), comment)
	if err != nil {
		return err
	}
	if currentComment == nil {
		return commands.ErrDeclined
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	return c.github.AddLabel(ctx, currentRepo, current.GetNumber(), strategy.AutoMergeLabel)
}

func (c *Command) eligibleForCommand(repo *github.Repository, pull *github.PullRequest) bool {
	return strategy.EligibleRepository(repo) && repo.GetAllowSquashMerge() && strategy.Eligible(pull) &&
		c.github.IsSameRepository(repo, pull) && github.HasPullRequestNodeID(pull)
}

func automationAlreadyRequested(pull *github.PullRequest) bool {
	return pull.GetAutoMerge() != nil || github.HasLabel(pull.GetLabels(), strategy.AutoMergeLabel)
}

// commandAuthorizesAutoMerge requires the original command to be strictly newer
// than every label removal and auto-merge disablement. Equal timestamps defer.
func commandAuthorizesAutoMerge(events []*github.IssueEvent, requestedAt time.Time) bool {
	_, removedAt, disabledAt := github.LatestAutomationEventTimes(events, strategy.AutoMergeLabel)

	return !requestedAt.IsZero() && requestedAt.After(removedAt) && requestedAt.After(disabledAt)
}
