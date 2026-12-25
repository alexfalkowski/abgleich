package review

import (
	_ "embed"

	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/slices"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/google/go-github/v93/github"
)

// Native REST reviews omit performed_via_github_app. Authenticated GraphQL
// authorship identifies this installation without trusting a login or body marker.
//
//go:embed graphql/review_authors.gql
var reviewAuthorsQuery string

// HasAppReview authenticates possible App reviews in batches so forged markers cannot
// cause one API request per review. Missing or mismatched data fails closed.
func (s *Service) HasAppReview(ctx context.Context, reviews []*github.PullRequestReview) (bool, error) {
	authored, err := s.AppReviews(ctx, reviews)
	return len(authored) > 0, err
}

// AppReviews returns authenticated App reviews in their input order. Authorship
// is checked in batches; incomplete or mismatched responses fail closed.
func (s *Service) AppReviews(ctx context.Context, reviews []*github.PullRequestReview) ([]*github.PullRequestReview, error) {
	var ids []string
	for _, review := range reviews {
		// REST can omit the user. GraphQL still checks whether the App authored the review.
		switch review.GetUser().GetType() {
		case userBot, strings.Empty:
			ids = append(ids, review.GetNodeID())
		}
	}

	authored := make(map[string]bool, len(ids))
	for batch := range slices.Chunk(ids, api.PageSize) {
		body := PullRequestReviewAuthorsRequest{Query: reviewAuthorsQuery}
		body.Variables.IDs = batch

		data, failures, err := s.client.GraphQL[pullRequestReviewAuthorsData](ctx, body)
		if err != nil {
			return nil, err
		}
		if err := failures.Validate(); err != nil {
			return nil, errors.Prefix("github: review authorship", err)
		}
		if err := data.validate(batch); err != nil {
			return nil, err
		}

		for _, node := range data.Nodes {
			authored[node.ID] = *node.ViewerDidAuthor
		}
	}

	var matches []*github.PullRequestReview
	for _, review := range reviews {
		if authored[review.GetNodeID()] {
			matches = append(matches, review)
		}
	}
	return matches, nil
}

// PullRequestReviewAuthorsRequest queries authenticated authorship for a batch
// of review node IDs.
type PullRequestReviewAuthorsRequest struct {
	// Query contains the GraphQL operation submitted with these variables.
	Query string `json:"query"`

	// Variables binds the operation's GraphQL arguments.
	Variables struct {
		// IDs lists review node IDs whose authenticated authorship must be checked.
		IDs []string `json:"ids"`
	} `json:"variables"`
}

type pullRequestReviewAuthorsData struct {
	// Nodes returns one authorship result for each requested review identity.
	Nodes []*struct {
		// ViewerDidAuthor reports authenticated viewer authorship; nil cannot establish ownership.
		ViewerDidAuthor *bool `json:"viewer_did_author"`

		// ID identifies the review whose authorship was returned.
		ID string `json:"id"`
	} `json:"nodes"`
}

// validate requires exactly one explicit authorship result for every requested
// ID, regardless of response order. False is a valid authorship result.
func (d *pullRequestReviewAuthorsData) validate(expectedIDs []string) error {
	if len(d.Nodes) != len(expectedIDs) {
		return errors.New("github: review authorship returned an incomplete batch")
	}

	expected := make(map[string]bool, len(expectedIDs))
	for _, id := range expectedIDs {
		expected[id] = true
	}
	for _, node := range d.Nodes {
		if node == nil || !expected[node.ID] || node.ViewerDidAuthor == nil {
			return errors.New("github: review authorship returned no matching review")
		}
		delete(expected, node.ID)
	}

	return nil
}
