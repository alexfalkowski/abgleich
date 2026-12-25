package review

import (
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/google/go-github/v93/github"
)

const (
	graphQLOpen   = "OPEN"
	graphQLClosed = "CLOSED"
	graphQLMerged = "MERGED"
)

// Thread contains the state and authenticated ownership needed to maintain
// an existing conversation. IsAppAuthor requires both its root and parent review.
type Thread struct {
	// ID is the GraphQL node identity used for final rechecks and resolution.
	ID string

	// ReviewBody contains the parent review's result marker for feature ownership checks.
	ReviewBody string

	// IsOutdated reports stale placement from GitHub, without establishing that a finding was fixed.
	IsOutdated bool

	// IsResolved reports whether the conversation is already closed.
	IsResolved bool

	// ViewerCanResolve reports whether the authenticated installation may resolve the thread.
	ViewerCanResolve bool

	// IsAppAuthor requires API-authenticated Bot authorship of both the root comment and parent review.
	IsAppAuthor bool
}

type threadPullRequest struct {
	// ID must match the target PR's GraphQL node ID.
	ID string `json:"id"`

	// State must be one of GitHub's open, closed, or merged states.
	State string `json:"state"`

	// Repository identifies the repository in which the PR number is valid.
	Repository struct {
		// NameWithOwner is compared case-insensitively with the target repository's full name.
		NameWithOwner string `json:"nameWithOwner"`
	} `json:"repository"`

	// Number must match the target PR within that repository.
	Number int `json:"number"`
}

func (p *threadPullRequest) matches(repo *github.Repository, pull *github.PullRequest) bool {
	sameNodeID := p.ID == pull.GetNodeID()
	sameNumber := p.Number == pull.GetNumber()
	sameRepository := strings.ToLower(p.Repository.NameWithOwner) == strings.ToLower(repo.GetFullName())
	validState := p.State == graphQLOpen || p.State == graphQLClosed || p.State == graphQLMerged

	return sameNodeID && sameNumber && sameRepository && validState
}

type reviewThreadNode struct {
	// ID selects the thread for rechecks and resolution.
	ID string `json:"id"`

	// IsOutdated reports whether GitHub considers the comment location stale.
	IsOutdated *bool `json:"isOutdated"`

	// IsResolved reports whether the conversation has already been closed.
	IsResolved *bool `json:"isResolved"`

	// ViewerCanResolve reports whether GitHub permits this installation to resolve the thread.
	ViewerCanResolve *bool `json:"viewerCanResolve"`

	// PullRequest ties the thread to the PR being reviewed.
	PullRequest threadPullRequest `json:"pullRequest"`

	// Comments supplies the root comment used to verify App ownership.
	Comments struct {
		// Nodes must contain exactly one root comment.
		Nodes []*struct {
			// ID identifies the root comment returned by GitHub.
			ID string `json:"id"`

			// ViewerDidAuthor reports whether the authenticated viewer wrote the root comment.
			ViewerDidAuthor *bool `json:"viewerDidAuthor"`

			// Author supplies the account type required to verify Bot authorship.
			Author struct {
				// Type must be Bot for the App to own the comment.
				Type string `json:"__typename"`
			} `json:"author"`

			// Review supplies the parent review used to verify App ownership and identify the feature.
			Review *struct {
				// ID identifies the parent review returned by GitHub.
				ID string `json:"id"`

				// Body carries the result marker that identifies the review feature.
				Body *string `json:"body"`

				// ViewerDidAuthor reports whether the authenticated viewer submitted the review.
				ViewerDidAuthor *bool `json:"viewerDidAuthor"`

				// Author supplies the review author's account type independently of the comment author.
				Author struct {
					// Type must be Bot for the App to own the review.
					Type string `json:"__typename"`
				} `json:"author"`

				// PullRequest must identify the same PR as the thread.
				PullRequest threadPullRequest `json:"pullRequest"`
			} `json:"pullRequestReview"`
		} `json:"nodes"`
	} `json:"comments"`
}

func (n *reviewThreadNode) validate(repo *github.Repository, pull *github.PullRequest) (*Thread, error) {
	if n == nil || strings.IsEmpty(n.ID) || n.IsOutdated == nil || n.IsResolved == nil || n.ViewerCanResolve == nil || !n.PullRequest.matches(repo, pull) {
		return nil, errors.New("github: review thread returned incomplete or mismatched state")
	}
	if err := n.validateOwnership(repo, pull); err != nil {
		return nil, err
	}
	return n.snapshot(), nil
}

func (n *reviewThreadNode) snapshot() *Thread {
	root := n.Comments.Nodes[0]
	review := root.Review
	return &Thread{
		ID: n.ID, ReviewBody: *review.Body, IsOutdated: *n.IsOutdated, IsResolved: *n.IsResolved, ViewerCanResolve: *n.ViewerCanResolve,
		IsAppAuthor: *root.ViewerDidAuthor && *review.ViewerDidAuthor && root.Author.Type == userBot && review.Author.Type == userBot,
	}
}

func (n *reviewThreadNode) validateOwnership(repo *github.Repository, pull *github.PullRequest) error {
	if len(n.Comments.Nodes) != 1 || n.Comments.Nodes[0] == nil {
		return errors.New("github: review thread returned no root comment")
	}

	root := n.Comments.Nodes[0]
	review := root.Review
	if strings.IsEmpty(root.ID) || root.ViewerDidAuthor == nil || review == nil {
		return errors.New("github: review thread returned incomplete ownership")
	}
	if strings.IsEmpty(review.ID) || review.Body == nil || review.ViewerDidAuthor == nil || !review.PullRequest.matches(repo, pull) {
		return errors.New("github: review thread returned incomplete or mismatched review ownership")
	}

	return nil
}
