package workflow

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/review/internal/threads"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-sync"
)

// ReviewCommand is the exact /ab suffix authorizing all configured review features.
const ReviewCommand = "review"

// ReviewCommandName returns the exact /ab suffix for the given review feature.
func ReviewCommandName(name string) string {
	return strings.Concat(ReviewCommand, " ", name)
}

// ReviewProfile supplies the identity, model, and instructions for
// one review command. Feature packages own these values and registration.
type ReviewProfile struct {
	// Name identifies the feature in commands, jobs, and saved review results.
	Name string

	// Title labels the review in published replies and failure feedback.
	Title string

	// ModelConfig selects this feature's provider, model, and optional effort.
	ai.ModelConfig

	// Instructions supplies the feature-owned review prompt.
	Instructions string
}

func newReviewTask(event *github.IssueCommentEvent, command string) *reviewTask {
	return &reviewTask{
		repository: event.GetRepo(),
		request:    &github.PullRequest{Number: event.GetIssue().Number},
		issue:      sources.ParseIssueReference(event.GetIssue().GetBody()),
		comment:    event.GetComment(),
		command:    command,
	}
}

type reviewTask struct {
	repository *github.Repository
	request    *github.PullRequest
	comment    *github.IssueComment
	command    string
	issue      sources.IssueReference
}

// Command owns shared review consent, revision checks, deduplication, and queued
// work. Each instance has independent state; successful results retain its feature name.
type Command struct {
	github      github.Service
	provider    ai.Provider
	sources     *sources.Registry
	publication *sync.Worker
	queue       *commands.Queue[reviewKey]
	admission   *admission
	consent     consent
	threads     *threads.Reconciler
	profile     ReviewProfile
}

// Handle refreshes human consent and queues one revision-specific review.
// A conflicting request or a full queue returns [commands.ErrInProgress].
// A nil Command represents a disabled feature and declines the request.
func (c *Command) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	if c == nil {
		return commands.ErrDeclined
	}

	return c.admission.handle(ctx, event, ReviewCommandName(c.profile.Name), []*Command{c})
}

func (c *Command) history(task *reviewTask) history.Session {
	return history.NewSession(c.github, task.repository, task.request, c.profile.Name)
}
