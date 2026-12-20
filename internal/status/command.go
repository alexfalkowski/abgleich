package status

import (
	"encoding/hex"

	"github.com/alexfalkowski/abgleich/internal/automerge"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/time"
)

const statusCommand = "status"

var _ commands.Handler = (*Command)(nil)

// NewCommand combines automerge policy with local progress from registered commands.
func NewCommand(service github.Service, reconciler *automerge.Reconciler, authorizer *commands.Authorizer, dispatcher *commands.Dispatcher) *Command {
	return &Command{github: service, automerge: reconciler, authorizer: authorizer, dispatcher: dispatcher}
}

// Command publishes one bounded policy explanation within the delivery
// deadline. It never requests automation; redelivery can publish another reply.
type Command struct {
	github     github.Service
	automerge  *automerge.Reconciler
	authorizer *commands.Authorizer
	dispatcher *commands.Dispatcher
}

// Handle revalidates the requester and observed state before publishing. A
// changed snapshot or unconfirmed publication fails without a mutation retry.
func (c *Command) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	repo, err := c.github.GetRepository(ctx, event.GetRepo())
	if err != nil {
		return err
	}

	pull, err := c.github.GetPullRequest(ctx, repo, event.GetIssue().GetNumber())
	if err != nil {
		return err
	}

	if pull.GetNumber() != event.GetIssue().GetNumber() || !c.github.IsBaseRepository(repo, pull) {
		return commands.ErrPullRequestChanged
	}

	comment, err := c.authorizer.Authorize(ctx, statusCommand, repo, pull.GetNumber(), event.GetComment())
	if err != nil {
		return err
	}
	if comment == nil {
		return commands.ErrDeclined
	}

	// Only the validated SHA is interpolated from PR text. All policy prose is
	// fixed, so remote titles, branch names, and errors cannot expand the reply.
	sha := pull.GetHead().GetSHA()
	if _, err := hex.DecodeString(sha); err != nil || len(sha) != 40 {
		return errors.New("status: pull request has invalid head SHA")
	}

	assessment := c.automerge.Assess(ctx, repo, pull)
	reviews := c.dispatcher.Progress("review", pull.GetNodeID())
	checkedAt := time.Now()
	if err := c.recheck(ctx, repo, pull); err != nil {
		return err
	}

	message := reply(assessment, pull, event.GetComment().GetID(), checkedAt, reviews)
	return c.publish(ctx, repo, pull, event.GetComment(), message)
}

func (c *Command) publish(ctx context.Context, repo *github.Repository, pull *github.PullRequest, comment *github.IssueComment, message Reply) error {
	current, err := c.authorizer.Authorize(ctx, statusCommand, repo, pull.GetNumber(), comment)
	if err != nil {
		return err
	}
	if current == nil {
		return commands.ErrDeclined
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	body, err := markdown.Render(statusTemplate, statusTemplate.Name(), message)
	if err != nil {
		return err
	}

	return c.github.AddComment(ctx, repo, pull.GetNumber(), body)
}

func (c *Command) recheck(ctx context.Context, repo *github.Repository, pull *github.PullRequest) error {
	currentRepo, err := c.github.GetRepository(ctx, repo)
	if err != nil {
		return err
	}

	current, err := c.github.GetPullRequest(ctx, currentRepo, pull.GetNumber())
	if err != nil {
		return err
	}

	if !c.automerge.SamePolicyState(currentRepo, repo, current, pull) {
		return commands.ErrPullRequestChanged
	}

	return nil
}
