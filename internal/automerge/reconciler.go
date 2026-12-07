package automerge

import (
	"strconv"

	"github.com/alexfalkowski/abgleich/internal/automerge/internal/strategy"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
)

type reconcileTrigger uint8

const (
	scheduledSweep reconcileTrigger = iota
	repositoryEvent
)

// NewReconciler constructs owner-wide reconciliation in Dependabot, label,
// and rebase order. A nil config uses the default policy. Each invocation
// discovers fresh repositories and pull requests.
func NewReconciler(service github.Service, cfg *Config) *Reconciler {
	strategies := []strategy.Strategy{
		strategy.NewDependabot(service, cfg.GetDependabotExclusions()),
		strategy.NewLabel(service),
		strategy.NewRebase(service),
	}
	return &Reconciler{github: service, config: cfg, strategies: strategies}
}

// Reconciler automates Dependabot and labeled PRs in opted-in repositories and
// keeps same-repository auto-merge branches current. Failures are isolated.
type Reconciler struct {
	github           github.Service
	config           *Config
	strategies       []strategy.Strategy
	repositoryCursor github.RepositoryCursor
}

// Reconcile discovers PRs, merges or enables auto-merge for eligible PRs, and
// rebases stale eligible branches. It joins failures and respects
// cancellation. Mutations are attempted once per PR; a later invocation discovers
// remote state after partial success or an ambiguous response.
func (r *Reconciler) Reconcile(ctx context.Context) error {
	repositories, err := r.github.ListRepositories(ctx)
	if err != nil {
		return err
	}

	var failures error
	for repository, cause := range r.repositoryCursor.Repositories(ctx, repositories) {
		if cause != nil {
			return errors.Join(failures, cause)
		}

		if err := r.reconcileRepository(ctx, repository, scheduledSweep); err != nil {
			failures = errors.Join(failures, errors.Prefix(strings.Concat("automerge: repository ", repository.GetFullName()), err))

			if github.IsRateLimited(err) || ctx.Err() != nil {
				return failures
			}
		}
	}

	return failures
}

// ReconcileRepository completes fresh installation discovery before checking
// one repository. Missing or no longer accessible repositories need no action;
// event payloads never supply repository settings or pull request state.
// Rebasing requires the configured completion signal on the current head.
func (r *Reconciler) ReconcileRepository(ctx context.Context, name string) error {
	repository, err := r.github.FindRepository(ctx, name)
	if err != nil || repository == nil {
		return err
	}

	return r.reconcileRepository(ctx, repository, repositoryEvent)
}

func (r *Reconciler) reconcileRepository(ctx context.Context, repository *github.Repository, trigger reconcileTrigger) error {
	repository, err := r.github.GetRepository(ctx, repository)
	if err != nil {
		return err
	}

	if !eligibleRepository(repository) {
		return nil
	}

	pulls, err := r.github.ListOpenPullRequests(ctx, repository)
	if err != nil {
		return err
	}

	var failures error
	for _, pull := range pulls {
		if cause := context.Cause(ctx); cause != nil {
			return errors.Join(failures, cause)
		}

		if r.matchingStrategy(repository, pull) == nil {
			continue
		}

		if err := r.reconcilePullRequest(ctx, repository, pull.GetNumber(), trigger); err != nil {
			failures = errors.Join(failures, errors.Prefix(strings.Concat("automerge: pull request #", strconv.Itoa(pull.GetNumber())), err))

			if github.IsRateLimited(err) || ctx.Err() != nil {
				return failures
			}
		}
	}

	return failures
}

func (r *Reconciler) reconcilePullRequest(ctx context.Context, repository *github.Repository, number int, trigger reconcileTrigger) error {
	pull, err := r.github.GetPullRequest(ctx, repository, number)
	if err != nil {
		return err
	}

	selected := r.matchingStrategy(repository, pull)
	if selected == nil {
		return nil
	}

	if err := github.ValidatePullRequestMetadata(pull); err != nil {
		return err
	}

	if rebase, ok := selected.(*strategy.Rebase); ok && trigger == repositoryEvent {
		return rebase.ReconcileAfterChecks(ctx, repository, pull, r.config.GetCompletionCheck())
	}

	return selected.Reconcile(ctx, repository, pull)
}

func (r *Reconciler) matchingStrategy(repository *github.Repository, pull *github.PullRequest) strategy.Strategy {
	for _, s := range r.strategies {
		if s.Matches(repository, pull) {
			return s
		}
	}

	return nil
}

func eligibleRepository(repository *github.Repository) bool {
	return !repository.GetArchived() && !repository.GetDisabled() && repository.GetAllowAutoMerge()
}
