package review

import (
	_ "embed"

	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/google/go-github/v93/github"
)

// reviewThreadFields keeps discovery and final rechecks on the same evidence.
// Only the root comment is needed: viewerDidAuthor on it and its parent review
// authenticates App ownership, while the review body identifies the feature's
// result namespace. Replies do not affect maintenance eligibility.
//
//go:embed graphql/review_thread_fields.gql
var reviewThreadFields string

// reviewThreadsQuery pages through a PR's inline conversations by PR node ID.
// Parent identities prevent accepting threads from another PR or repository;
// pageInfo lets the caller finish discovery before resolving any thread.
//
//go:embed graphql/review_threads.gql
var reviewThreadsQuery string

// reviewThreadQuery refreshes one candidate by thread node ID before resolution.
// The shared fields recheck ownership, outdated/resolved state, permission,
// and whether the parent PR is still open.
//
//go:embed graphql/review_thread.gql
var reviewThreadQuery string

// ListReviewThreads reads complete pagination and only the root of each thread.
func (s *Service) ListReviewThreads(ctx context.Context, repo *github.Repository, pull *github.PullRequest) ([]*Thread, error) {
	body := ThreadsRequest{Query: reviewThreadsQuery + reviewThreadFields}
	body.Variables.ID = pull.GetNodeID()

	var threads []*Thread
	for {
		data, failures, err := s.client.GraphQL[reviewThreadsData](ctx, body)
		if err != nil {
			return nil, err
		}
		if err := failures.Validate(); err != nil {
			return nil, err
		}
		if err := data.validate(repo, pull); err != nil {
			return nil, err
		}

		page := data.Node.ReviewThreads
		for _, wire := range page.Nodes {
			thread, err := wire.validate(repo, pull)
			if err != nil {
				return nil, err
			}
			threads = append(threads, thread)
		}
		if !*page.PageInfo.HasNextPage {
			return threads, nil
		}

		cursor := page.PageInfo.EndCursor

		if body.Variables.After != nil && *cursor == *body.Variables.After {
			return nil, errors.New("github: review threads returned no advancing cursor")
		}
		body.Variables.After = cursor
	}
}

// GetReviewThread refreshes state and authenticated ownership for one thread.
// A closed parent PR returns nil so callers leave its conversations unchanged.
func (s *Service) GetReviewThread(ctx context.Context, repo *github.Repository, pull *github.PullRequest, id string) (*Thread, error) {
	body := ThreadRequest{Query: reviewThreadQuery + reviewThreadFields}
	body.Variables.ID = id

	data, failures, err := s.client.GraphQL[reviewThreadData](ctx, body)
	if err != nil {
		return nil, err
	}
	if err := failures.Validate(); err != nil {
		return nil, err
	}

	wire := data.Node
	thread, err := wire.validate(repo, pull)
	if err != nil {
		return nil, err
	}
	if thread.ID != id {
		return nil, errors.New("github: review thread returned a different identity")
	}

	if wire.PullRequest.State != graphQLOpen {
		return nil, nil
	}

	return thread, nil
}

// ThreadsRequest queries one page of threads by pull request node ID.
// A nil After cursor starts pagination.
type ThreadsRequest struct {
	// Variables binds the operation's GraphQL arguments.
	Variables struct {
		// ID identifies the PR node whose inline conversations are requested.
		ID string `json:"id"`

		// After selects the next page; nil starts pagination.
		After *string `json:"after"`
	} `json:"variables"`

	// Query contains the GraphQL operation submitted with these variables.
	Query string `json:"query"`
}

type reviewThreadsData struct {
	// Node contains the requested PR and thread page; nil cannot establish identity.
	Node *struct {
		threadPullRequest

		// ReviewThreads contains one page of thread state and ownership evidence.
		ReviewThreads struct {
			// Nodes contains thread candidates; nil indicates an incomplete discovery page.
			Nodes []*reviewThreadNode `json:"nodes"`

			// PageInfo reports whether discovery must continue before the results are complete.
			PageInfo struct {
				// EndCursor selects the following page when HasNextPage is true.
				EndCursor *string `json:"endCursor"`

				// HasNextPage reports whether more results remain; nil indicates an incomplete response.
				HasNextPage *bool `json:"hasNextPage"`
			} `json:"pageInfo"`
		} `json:"reviewThreads"`
	} `json:"node"`
}

func (d *reviewThreadsData) validate(repo *github.Repository, pull *github.PullRequest) error {
	node := d.Node
	if node == nil || !node.matches(repo, pull) {
		return errors.New("github: review threads returned no matching pull request")
	}

	page := node.ReviewThreads
	if page.Nodes == nil || page.PageInfo.HasNextPage == nil {
		return errors.New("github: review threads returned an incomplete page")
	}
	if *page.PageInfo.HasNextPage {
		cursor := page.PageInfo.EndCursor
		if cursor == nil || strings.IsEmpty(*cursor) {
			return errors.New("github: review threads returned no next cursor")
		}
	}

	return nil
}

// ThreadRequest queries one review thread by its node ID.
type ThreadRequest struct {
	// Query contains the GraphQL operation submitted with these variables.
	Query string `json:"query"`

	// Variables binds the operation's GraphQL arguments.
	Variables struct {
		// ID identifies the thread node to refresh immediately before maintenance.
		ID string `json:"id"`
	} `json:"variables"`
}

type reviewThreadData struct {
	// Node contains the thread's current state and ownership evidence; nil fails validation.
	Node *reviewThreadNode `json:"node"`
}
