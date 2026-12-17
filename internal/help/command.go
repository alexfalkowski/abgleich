package help

import (
	_ "embed"

	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
)

const helpCommand = "help"

//go:embed help.md
var guide string

var _ commands.Handler = (*Command)(nil)

// NewCommand constructs the help command with shared comment authorization.
func NewCommand(service github.Service, authorizer *commands.Authorizer) *Command {
	return &Command{github: service, authorizer: authorizer}
}

// Command posts a command guide within the comment delivery deadline.
// Redelivery can publish another copy of the guide.
type Command struct {
	github     github.Service
	authorizer *commands.Authorizer
}

// Handle revalidates the PR and requester before publishing the guide.
func (c *Command) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	repo, err := c.github.GetRepository(ctx, event.GetRepo())
	if err != nil {
		return err
	}

	number := event.GetIssue().GetNumber()
	pull, err := c.github.GetPullRequest(ctx, repo, number)
	if err != nil {
		return err
	}
	if pull.GetNumber() != number || !c.github.IsBaseRepository(repo, pull) {
		return commands.ErrPullRequestChanged
	}

	comment, err := c.authorizer.Authorize(ctx, helpCommand, repo, number, event.GetComment())
	if err != nil {
		return err
	}
	if comment == nil {
		return commands.ErrDeclined
	}
	if err := ctx.Err(); err != nil {
		return err
	}

	return c.github.AddComment(ctx, repo, number, guide)
}
