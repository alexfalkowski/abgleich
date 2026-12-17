package github

import (
	"encoding/hex"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/google/go-github/v93/github"
)

// StatusSuccess identifies a completed successful commit status.
const StatusSuccess = "success"

// StatusFailure identifies a completed failing commit status.
const StatusFailure = "failure"

// StatusError identifies a completed commit status reporting an error.
const StatusError = "error"

// StatusPending identifies a commit status awaiting a result.
const StatusPending = "pending"

// CheckCompleted identifies a finished check run, independently of its conclusion.
const CheckCompleted = "completed"

// ListCheckRuns reads all latest check runs for an immutable head SHA. Missing
// pages, inconsistent totals, and checks for another revision reject the result.
func (s *service) ListCheckRuns(ctx context.Context, repo *Repository, sha string) ([]*CheckRun, error) {
	opts := &github.ListCheckRunsOptions{Filter: new("latest")}
	opts.PerPage = pageSize

	var checks []*CheckRun
	seen := make(map[int64]bool)

	for {
		page, response, err := s.client.Installation().Checks.ListCheckRunsForRef(ctx, repo.GetOwner().GetLogin(), repo.GetName(), sha, opts)
		if err != nil {
			return nil, errors.Prefix("github: check runs", err)
		}

		if err := validateCheckPage(page, sha, seen); err != nil {
			return nil, err
		}

		checks = append(checks, page.CheckRuns...)

		if response.NextPage == 0 {
			if len(checks) != page.GetTotal() {
				return nil, errors.New("github: check runs returned incomplete pagination")
			}

			return checks, nil
		}

		if response.NextPage <= opts.Page {
			return nil, errors.New("github: check runs returned invalid pagination")
		}

		opts.Page = response.NextPage
	}
}

// ListCommitStatuses reads all latest contexts for an immutable head SHA.
// Missing pages, duplicate contexts, and mismatched revisions reject the result.
func (s *service) ListCommitStatuses(ctx context.Context, repo *Repository, sha string) ([]*CommitStatus, error) {
	opts := &github.ListOptions{PerPage: pageSize}
	var statuses []*CommitStatus
	seen := make(map[string]bool)

	for {
		page, response, err := s.client.Installation().Repositories.GetCombinedStatus(ctx, repo.GetOwner().GetLogin(), repo.GetName(), sha, opts)
		if err != nil {
			return nil, errors.Prefix("github: commit statuses", err)
		}

		if err := validateStatusPage(page, sha, seen); err != nil {
			return nil, err
		}

		statuses = append(statuses, page.Statuses...)

		if response.NextPage == 0 {
			if len(statuses) != page.GetTotalCount() {
				return nil, errors.New("github: commit statuses returned incomplete pagination")
			}

			return statuses, nil
		}

		if response.NextPage <= opts.Page {
			return nil, errors.New("github: commit statuses returned invalid pagination")
		}

		opts.Page = response.NextPage
	}
}

// FindCommitStatus reads individual statuses in GitHub's newest-first order.
func (s *service) FindCommitStatus(ctx context.Context, repo *Repository, sha, name string) (*CommitStatus, error) {
	if !validStatusQuery(sha, name) {
		return nil, errors.New("github: commit status lookup requires a commit SHA and context")
	}

	opts := &github.ListOptions{Page: 1, PerPage: pageSize}
	seen := make(map[int64]bool)
	owner, repository := repo.GetOwner().GetLogin(), repo.GetName()
	expectedURL := strings.ToLower(strings.Concat(s.client.Installation().BaseURL(), "repos/", owner, "/", repository, "/statuses/", sha))

	for {
		page, response, err := s.client.Installation().Repositories.ListStatuses(ctx, owner, repository, sha, opts)
		if err != nil {
			return nil, errors.Prefix("github: commit status lookup", err)
		}
		if err := validateIndividualStatusPage(page, response, opts); err != nil {
			return nil, err
		}

		status, err := matchingStatus(page, seen, name, expectedURL)
		if status != nil || err != nil {
			return status, err
		}

		if response.NextPage == 0 {
			return nil, nil
		}
		opts.Page = response.NextPage
	}
}

func validStatusQuery(sha, name string) bool {
	_, err := hex.DecodeString(sha)
	return err == nil && len(sha) == 40 && !strings.IsEmpty(name)
}

func validateIndividualStatusPage(page []*CommitStatus, response *github.Response, opts *github.ListOptions) error {
	if response == nil || page == nil || len(page) > opts.PerPage {
		return errors.New("github: commit status lookup returned an incomplete page")
	}
	if response.NextPage != 0 && (response.NextPage != opts.Page+1 || len(page) == 0) {
		return errors.New("github: commit status lookup returned invalid pagination")
	}
	return nil
}

func matchingStatus(page []*CommitStatus, seen map[int64]bool, name, expectedURL string) (*CommitStatus, error) {
	for _, status := range page {
		id := status.GetID()
		if id <= 0 || seen[id] || strings.IsAnyEmpty(status.GetContext(), status.GetState()) {
			return nil, errors.New("github: commit status lookup returned incomplete or duplicate identity")
		}
		seen[id] = true

		if status.GetContext() == name {
			if location := status.GetURL(); !strings.IsEmpty(location) && strings.ToLower(location) != expectedURL {
				return nil, errors.New("github: commit status lookup returned mismatched identity")
			}
			return status, nil
		}
	}
	return nil, nil
}

func validateCheckPage(page *github.ListCheckRunsResults, sha string, seen map[int64]bool) error {
	if page == nil || page.Total == nil || page.CheckRuns == nil {
		return errors.New("github: check runs returned an incomplete page")
	}

	for _, check := range page.CheckRuns {
		id := check.GetID()
		sameHead := check.GetHeadSHA() == sha
		hasIdentity := id > 0 && !strings.IsAnyEmpty(check.GetName(), check.GetStatus())

		if !hasIdentity || seen[id] || !sameHead {
			return errors.New("github: check run has incomplete or mismatched identity")
		}

		seen[id] = true
	}

	return nil
}

func validateStatusPage(page *github.CombinedStatus, sha string, seen map[string]bool) error {
	isComplete := page != nil && page.TotalCount != nil && page.Statuses != nil
	sameHead := page.GetSHA() == sha
	if !isComplete || !sameHead {
		return errors.New("github: commit statuses returned an incomplete or mismatched page")
	}

	for _, status := range page.Statuses {
		name := status.GetContext()
		if strings.IsAnyEmpty(name, status.GetState()) || seen[name] {
			return errors.New("github: commit status has incomplete or duplicate identity")
		}

		seen[name] = true
	}

	return nil
}
