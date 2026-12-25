package strategy

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
)

// EligibleRepository applies the repository opt-in shared by reconciliation and commands.
func EligibleRepository(repository *github.Repository) bool {
	return !repository.GetArchived() && !repository.GetDisabled() && repository.GetAllowAutoMerge()
}

// Strategy checks snapshot eligibility locally, then refreshes state before
// acting. Callers select the first match for a sweep, including no-op and error
// outcomes, so an ambiguous mutation cannot fall through to another strategy.
type Strategy interface {
	// Matches evaluates eligibility from the supplied snapshots without remote calls.
	Matches(repository *github.Repository, pull *github.PullRequest) bool

	// Assess evaluates the selected policy without mutating GitHub. Call only
	// after Matches and metadata validation. Evidence failures return an error
	// with a decision identifying the unavailable evidence.
	Assess(ctx context.Context, repository *github.Repository, pull *github.PullRequest) (Decision, error)

	// Reconcile refreshes remote state before attempting at most one mutation.
	// Pull requests requiring no action return nil; failures are not retried.
	Reconcile(ctx context.Context, repository *github.Repository, pull *github.PullRequest) error
}

func reconcileMerge(ctx context.Context, service github.Service, repository *github.Repository, pull *github.PullRequest) error {
	currentRepo, err := refreshEligibleRepository(ctx, service, repository)
	if err != nil || currentRepo == nil {
		return err
	}

	decision, err := decideMerge(currentRepo, pull)
	if err != nil {
		return err
	}

	if decision.IsMerge() {
		return service.Merge(ctx, currentRepo, pull)
	}

	if decision.IsEnable() && pull.GetAutoMerge() == nil {
		return service.EnableAutoMerge(ctx, pull)
	}

	return nil
}

// refreshEligibleRepository returns nil when repository settings no longer permit automation.
func refreshEligibleRepository(ctx context.Context, service github.Service, repository *github.Repository) (*github.Repository, error) {
	current, err := service.GetRepository(ctx, repository)
	if err != nil || !EligibleRepository(current) {
		return nil, err
	}

	return current, nil
}
