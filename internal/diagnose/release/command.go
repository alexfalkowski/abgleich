package release

import (
	"encoding/hex"
	"strconv"

	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/circleci"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/pulumi"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/telemetry"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/alexfalkowski/go-signal/v2"
)

const (
	commandName = "diagnose release"
	repository  = "alexfalkowski/infraops"
	stack       = "apps/prod"
	deployBase  = "master"
)

// CommandParams supplies the optional configuration and command dependencies.
type CommandParams struct {
	// In marks this struct as an injected dependency group.
	signal.In

	// Config opts the repository and stack into release diagnosis.
	Config *Config

	// GitHub reads the release PR and manifest and posts the reply.
	GitHub github.Service

	// Providers resolves the AI connection selected by Config.
	Providers *ai.Registry

	// Authorizer rechecks command consent and current write permission.
	Authorizer *commands.Authorizer

	// Pulumi reads the stack update for the merge commit.
	Pulumi *pulumi.Service

	// CircleCI reads the deployment job for the merge commit.
	CircleCI *circleci.Service

	// Telemetry provides optional access to Einblick logs.
	Telemetry *telemetry.Client
}

// NewCommand resolves dependencies when the release feature is enabled.
func NewCommand(params CommandParams) (*Command, error) {
	config := params.Config
	if config == nil {
		return nil, nil
	}

	if strings.ToLower(config.Repository) != repository || config.Stack != stack {
		return nil, errors.New("release: repository must be alexfalkowski/infraops and stack must be apps/prod")
	}

	provider, err := params.Providers.Select(config.Provider)
	if err != nil {
		return nil, errors.Prefix("release", err)
	}

	return &Command{
		config: config, github: params.GitHub, provider: provider,
		authorizer: params.Authorizer, pulumi: params.Pulumi, circleci: params.CircleCI,
		telemetry: params.Telemetry, queue: commands.NewQueue[int64](),
	}, nil
}

// Command accepts release requests for processing outside the webhook deadline.
type Command struct {
	github     github.Service
	provider   ai.Provider
	config     *Config
	authorizer *commands.Authorizer
	pulumi     *pulumi.Service
	circleci   *circleci.Service
	telemetry  *telemetry.Client
	queue      *commands.Queue[int64]
}

// Handle checks admission and queues one diagnosis per command comment.
func (c *Command) Handle(ctx context.Context, event *github.IssueCommentEvent) error {
	if c == nil || !c.github.IsRepository(event.GetRepo(), c.config.Repository) {
		return commands.ErrDeclined
	}

	task := &releaseTask{
		repo: event.GetRepo(), pull: &github.PullRequest{Number: event.GetIssue().Number}, comment: event.GetComment(),
	}
	current, history, err := c.authorize(ctx, task)
	if err != nil {
		return err
	}
	if current == nil {
		return commands.ErrDeclined
	}
	id := current.comment.GetID()
	if c.hasDiagnosis(current.comment, history) || c.queue.ContainsFunc(func(queued int64) bool { return queued == id }) {
		return nil
	}

	target, err := findTarget(ctx, c.github, current.repo, current.pull)
	if errors.Is(err, errAmbiguousTarget) {
		// The worker explains ambiguous releases without querying deployment evidence.
		return c.enqueue(ctx, current)
	}
	if err != nil {
		return err
	}
	if strings.IsEmpty(target.Service) {
		return commands.ErrDeclined
	}

	current.target = target
	return c.enqueue(ctx, current)
}

type releaseTask struct {
	repo    *github.Repository
	pull    *github.PullRequest
	comment *github.IssueComment
	target  releaseTarget
}

func (c *Command) enqueue(ctx context.Context, task *releaseTask) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return c.queue.Enqueue(task.comment.GetID(), func(ctx context.Context, _ int) (time.Duration, error) {
		return 0, c.process(ctx, task)
	})
}

func (c *Command) authorize(ctx context.Context, task *releaseTask) (*releaseTask, []*github.IssueComment, error) {
	if err := c.github.ValidateInstallation(ctx); err != nil {
		return nil, nil, err
	}

	repo, err := c.github.GetRepository(ctx, task.repo)
	if err != nil {
		return nil, nil, err
	}

	pull, err := c.github.GetPullRequest(ctx, repo, task.pull.GetNumber())
	if err != nil {
		return nil, nil, err
	}
	if !c.eligible(repo, pull, task.pull) {
		return nil, nil, nil
	}

	comment, history, err := c.authorizer.AuthorizeWithHistory(ctx, commandName, repo, pull.GetNumber(), task.comment)
	if err != nil || comment == nil {
		return nil, nil, err
	}

	return &releaseTask{repo: repo, pull: pull, comment: comment, target: task.target}, history, nil
}

func (c *Command) eligible(repo *github.Repository, pull, expected *github.PullRequest) bool {
	isConfiguredRepo := c.github.IsRepository(repo, c.config.Repository)
	isActiveRepo := !repo.GetArchived() && !repo.GetDisabled()
	if !isConfiguredRepo || !isActiveRepo {
		return false
	}
	matchesTarget := pull.GetNumber() == expected.GetNumber() && c.github.IsBaseRepository(repo, pull)
	if !mergedReleasePull(pull) || !matchesTarget {
		return false
	}
	if strings.IsEmpty(expected.GetNodeID()) {
		return true
	}

	samePull := c.github.IsSamePullRequestIdentity(repo, pull, expected)
	sameMerge := pull.GetMergeCommitSHA() == expected.GetMergeCommitSHA()
	return samePull && sameMerge
}

func (c *Command) hasDiagnosis(comment *github.IssueComment, history []*github.IssueComment) bool {
	marker := resultMarker(comment)
	return c.github.LatestAppComment(history, func(body string) bool {
		return strings.HasSuffix(body, marker)
	}) != nil
}

func mergedReleasePull(pull *github.PullRequest) bool {
	sha := pull.GetMergeCommitSHA()
	_, err := hex.DecodeString(sha)
	hasMergeSHA := err == nil && len(sha) == 40
	merged := pull.GetMerged() && !pull.GetMergedAt().IsZero()
	targetsDeployment := pull.GetBase().GetRef() == deployBase

	return merged && targetsDeployment && github.HasPullRequestNodeID(pull) && hasMergeSHA
}

func resultMarker(comment *github.IssueComment) string {
	return markdown.ResultMarker("diagnose-release", 1, strconv.FormatInt(comment.GetID(), 10))
}
