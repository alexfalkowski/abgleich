package github

import (
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/google/go-github/v93/github"
)

// PullOpen identifies an open pull request in REST responses and filters.
const PullOpen = "open"

// PullClosed includes merged pull requests in REST responses.
const PullClosed = "closed"

// MergeableClean indicates that GitHub reports no mergeability blockers.
const MergeableClean = "clean"

// MergeableUnstable indicates non-passing checks while the pull request remains mergeable.
const MergeableUnstable = "unstable"

// HasPullRequestNodeID checks the identity required by GraphQL operations.
// A numeric pull request ID does not substitute for its node ID.
func HasPullRequestNodeID(pull *PullRequest) bool {
	return !strings.IsEmpty(pull.GetNodeID())
}

// ValidatePullRequestMetadata requires a node ID, head SHA, branch references,
// and repository names before guarded automation. Callers decide which PRs need
// this validation, so incomplete snapshots of ineligible PRs can be ignored.
func ValidatePullRequestMetadata(pull *PullRequest) error {
	head, base := pull.GetHead(), pull.GetBase()
	if strings.IsAnyEmpty(
		pull.GetNodeID(),
		head.GetSHA(),
		head.GetRef(),
		head.GetRepo().GetFullName(),
		base.GetRef(),
		base.GetRepo().GetFullName(),
	) {
		return errors.New("github: pull request is missing branch metadata")
	}

	return nil
}

// ListOpenPullRequests returns all open pull requests for repo, oldest first by
// creation time. Every page must succeed before results are returned, so callers
// can finish pagination before mutating branches.
func (s *service) ListOpenPullRequests(ctx context.Context, repo *Repository) ([]*PullRequest, error) {
	var pulls []*PullRequest
	seen := make(map[int]bool)
	opts := &github.PullRequestListOptions{State: PullOpen, Sort: "created", Direction: "asc", PerPage: pageSize}

	for {
		page, response, err := s.client.Installation().PullRequests.List(ctx, repo.GetOwner().GetLogin(), repo.GetName(), opts)
		if err != nil {
			return nil, errors.Prefix("github: list pull requests", err)
		}

		if page == nil {
			return nil, errors.New("github: pull requests returned an incomplete page")
		}

		// New pull requests can shift page boundaries while discovery is running.
		for _, pull := range page {
			if seen[pull.GetNumber()] {
				continue
			}

			seen[pull.GetNumber()] = true
			pulls = append(pulls, pull)
		}

		if response.NextPage == 0 {
			break
		}

		opts.Page = response.NextPage
	}

	return pulls, nil
}

// HasOpenBranchPullRequest uses separate base and head filters so unrelated PR
// changes cannot move a matching PR across pages during a deletion recheck.
func (s *service) HasOpenBranchPullRequest(ctx context.Context, repo *Repository, branch string) (bool, error) {
	filters := []github.PullRequestListOptions{
		{State: PullOpen, Base: branch, PerPage: 1},
		{State: PullOpen, Head: branchPullRequestHead(repo, branch), PerPage: 1},
	}

	for _, opts := range filters {
		pulls, response, err := s.client.Installation().PullRequests.List(ctx, repo.GetOwner().GetLogin(), repo.GetName(), &opts)
		if err != nil {
			return false, errors.Prefix("github: check open branch pull requests", err)
		}

		if pulls == nil || (len(pulls) == 0 && response.NextPage != 0) {
			return false, errors.New("github: open branch pull requests returned an incomplete page")
		}

		for _, pull := range pulls {
			if err := s.validateOpenBranchPullRequest(repo, pull, &opts); err != nil {
				return false, err
			}
		}

		if len(pulls) != 0 {
			return true, nil
		}
	}

	return false, nil
}

// GetPullRequest reads a fresh pull request snapshot by number from repo,
// including its current auto-merge and branch state.
func (s *service) GetPullRequest(ctx context.Context, repo *Repository, number int) (*PullRequest, error) {
	pull, _, err := s.client.Installation().PullRequests.Get(ctx, repo.GetOwner().GetLogin(), repo.GetName(), number)
	if err != nil {
		return nil, errors.Prefix("github: get pull request", err)
	}

	return pull, nil
}

func (s *service) validateOpenBranchPullRequest(repo *Repository, pull *PullRequest, filter *github.PullRequestListOptions) error {
	if err := ValidatePullRequestMetadata(pull); err != nil {
		return err
	}

	if pull.GetState() != PullOpen || !s.IsBaseRepository(repo, pull) {
		return errors.New("github: open branch pull request returned mismatched metadata")
	}

	if !strings.IsEmpty(filter.Base) && pull.GetBase().GetRef() != filter.Base {
		return errors.New("github: open pull request returned a different base branch")
	}

	// The head filter identifies an owner and ref. A fork owned by the same
	// account can also match that filter, so require the repository as well.
	checksHead := !strings.IsEmpty(filter.Head)
	sameRepository := s.IsSameRepository(repo, pull)
	sameHead := branchPullRequestHead(repo, pull.GetHead().GetRef()) == filter.Head
	if checksHead && (!sameRepository || !sameHead) {
		return errors.New("github: open pull request returned a different head branch")
	}

	return nil
}

func branchPullRequestHead(repo *Repository, branch string) string {
	return strings.Concat(repo.GetOwner().GetLogin(), ":", branch)
}
