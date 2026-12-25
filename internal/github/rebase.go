package github

import (
	_ "embed"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
)

const updateRebase = "REBASE"

// GitHub exposes server-side rebases through GraphQL, while the REST branch
// update only merges. Keep using go-github's authenticated request transport.
// https://docs.github.com/en/graphql/reference/pulls#updatepullrequestbranch
//
//go:embed graphql/rebase.gql
var rebaseMutation string

// Rebase requests a server-side rebase using pull's node ID and expected head
// SHA. HTTP failures, GraphQL errors, and mismatched response IDs are errors.
// Success confirms acceptance, not completion; the mutation is not retried.
func (s *service) Rebase(ctx context.Context, pull *PullRequest) error {
	nodeID := pull.GetNodeID()
	body := UpdatePullRequestBranchRequest{Query: rebaseMutation}
	body.Variables.Input = UpdatePullRequestBranchInput{
		PullRequestID: nodeID, ExpectedHeadOID: pull.GetHead().GetSHA(), UpdateMethod: updateRebase,
	}

	data, failures, err := s.client.GraphQL[updatePullRequestBranchData](ctx, body)
	if err != nil {
		return err
	}
	if err := failures.Validate(); err != nil {
		return errors.Prefix("github: rebase", err)
	}
	if data.Update.PullRequest.ID != nodeID {
		return errors.New("github: rebase returned no matching pull request")
	}

	return nil
}

// UpdatePullRequestBranchInput supplies GitHub's branch-update arguments.
// ExpectedHeadOID rejects concurrent head changes; UpdateMethod selects REBASE
// or MERGE.
type UpdatePullRequestBranchInput struct {
	// PullRequestID identifies the target PR by its GraphQL node ID, rather than its numeric ID.
	PullRequestID string `json:"pullRequestId"`

	// ExpectedHeadOID guards the mutation against concurrent changes to the PR head commit.
	ExpectedHeadOID string `json:"expectedHeadOid"`

	// UpdateMethod selects the GitHub update strategy; the worker requests REBASE.
	UpdateMethod string `json:"updateMethod"`
}

// UpdatePullRequestBranchRequest encodes a branch-update mutation. Query must
// declare $input with the GraphQL type UpdatePullRequestBranchInput.
type UpdatePullRequestBranchRequest struct {
	// Query contains the GraphQL operation submitted with these variables.
	Query string `json:"query"`

	// Variables binds the operation's GraphQL arguments.
	Variables struct {
		// Input supplies the mutation arguments, including the target identity.
		Input UpdatePullRequestBranchInput `json:"input"`
	} `json:"variables"`
}

type updatePullRequestBranchData struct {
	// Update identifies the PR accepted for a branch update.
	Update struct {
		// PullRequest identifies the PR for which GitHub accepted the branch update.
		PullRequest struct {
			// ID must match the node ID sent with the mutation.
			ID string `json:"id"`
		} `json:"pullRequest"`
	} `json:"updatePullRequestBranch"`
}
