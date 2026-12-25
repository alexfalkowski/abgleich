package review

import (
	_ "embed"

	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/google/go-github/v93/github"
)

// resolveReviewThreadMutation returns the thread ID and resolved state so the
// service can confirm acceptance. GitHub has no expected-state guard; callers
// refresh eligibility beforehand, but a change after that read can still race.
// https://docs.github.com/en/graphql/reference/pulls#resolvereviewthread
//
//go:embed graphql/resolve_review_thread.gql
var resolveReviewThreadMutation string

// ResolveReviewThread confirms matching resolved state without retrying failures.
// Callers own eligibility and must refresh the PR and thread before mutation.
func (s *Service) ResolveReviewThread(ctx context.Context, _ *github.Repository, _ *github.PullRequest, thread *Thread) error {
	body := ResolveReviewThreadRequest{Query: resolveReviewThreadMutation}
	body.Variables.Input.ThreadID = thread.ID

	data, failures, err := s.client.GraphQL[resolveReviewThreadData](ctx, body)
	if err != nil {
		return err
	}
	if err := failures.Validate(); err != nil {
		return err
	}

	resolved := data.Resolve.Thread
	sameThread := resolved != nil && resolved.ID == thread.ID
	isResolved := resolved != nil && resolved.IsResolved != nil && *resolved.IsResolved

	if !sameThread || !isResolved {
		return errors.New("github: resolve review thread returned no matching resolved thread")
	}

	return nil
}

// ResolveReviewThreadRequest resolves a thread by node ID without an
// expected-state guard; callers must refresh eligibility before submission.
type ResolveReviewThreadRequest struct {
	// Query contains the GraphQL operation submitted with these variables.
	Query string `json:"query"`

	// Variables binds the operation's GraphQL arguments.
	Variables struct {
		// Input supplies the mutation arguments, including the target identity.
		Input struct {
			// ThreadID identifies the thread to resolve after final eligibility rechecks.
			ThreadID string `json:"threadId"`
		} `json:"input"`
	} `json:"variables"`
}

type resolveReviewThreadData struct {
	// Resolve contains the resolveReviewThread acceptance payload.
	Resolve struct {
		// Thread confirms the target thread and its resolved state; nil cannot confirm acceptance.
		Thread *struct {
			// ID must match the requested thread node ID to confirm acceptance.
			ID string `json:"id"`

			// IsResolved must be present and true to confirm that the mutation resolved the thread.
			IsResolved *bool `json:"isResolved"`
		} `json:"thread"`
	} `json:"resolveReviewThread"`
}
