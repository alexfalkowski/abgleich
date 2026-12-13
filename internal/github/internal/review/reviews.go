package review

import (
	"strconv"

	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/google/go-github/v93/github"
)

// Event selects the verdict requested when publishing a native review.
type Event string

// String returns the event value sent when publishing a review.
func (e Event) String() string {
	return string(e)
}

// State identifies the recorded outcome of a submitted or dismissed review.
type State string

// String returns the state value recorded by GitHub.
func (s State) String() string {
	return string(s)
}

// Comment submits feedback without approving or requesting changes.
const Comment Event = "COMMENT"

// Approve submits an approving review.
const Approve Event = "APPROVE"

// RequestChanges submits findings that request changes.
const RequestChanges Event = "REQUEST_CHANGES"

// Commented identifies submitted feedback without a verdict.
const Commented State = "COMMENTED"

// Approved identifies a submitted approval.
const Approved State = "APPROVED"

// ChangesRequested identifies a submitted request for changes.
const ChangesRequested State = "CHANGES_REQUESTED"

// Dismissed identifies a review dismissed after submission.
const Dismissed State = "DISMISSED"

const userBot = "Bot"

var reviewStates = map[Event]State{
	Comment:        Commented,
	Approve:        Approved,
	RequestChanges: ChangesRequested,
}

// AddReview submits one review pinned to pull's reviewed head. A
// concurrent push may make it old; commit_id is not a current-head guard.
func (s *Service) AddReview(ctx context.Context, repo *github.Repository, pull *github.PullRequest, review *github.PullRequestReviewRequest) error {
	publication := *review
	expectedState, ok := reviewStates[Event(publication.GetEvent())]
	if !ok {
		return errors.New("github: unsupported review event")
	}
	publication.CommitID = new(pull.GetHead().GetSHA())

	created, _, err := s.client.Installation().PullRequests.CreateReview(ctx, repo.GetOwner().GetLogin(), repo.GetName(), pull.GetNumber(), &publication)
	if err != nil {
		return err
	}

	if err := s.validateReview(repo, pull, created); err != nil {
		return err
	}

	bodyMatches := created.GetBody() == publication.GetBody()
	commitMatches := created.GetCommitID() == publication.GetCommitID()
	stateMatches := created.GetState() == expectedState.String()
	isSubmitted := !created.GetSubmittedAt().IsZero()
	if !bodyMatches || !commitMatches || !stateMatches || !isSubmitted {
		return errors.New("github: review publication returned mismatched content or submission state")
	}

	authored, err := s.HasAppReview(ctx, []*github.PullRequestReview{created})
	if err != nil {
		return err
	}
	if !authored {
		return errors.New("github: review publication returned no authenticated App author")
	}

	return nil
}

// ListReviews collects every native review page before returning history.
func (s *Service) ListReviews(ctx context.Context, repo *github.Repository, pull *github.PullRequest) ([]*github.PullRequestReview, error) {
	pullRequests := s.client.Installation().PullRequests
	owner := repo.GetOwner().GetLogin()
	name := repo.GetName()
	number := pull.GetNumber()
	var reviews []*github.PullRequestReview
	opts := &github.ListOptions{PerPage: api.PageSize}

	for {
		page, response, err := pullRequests.ListReviews(ctx, owner, name, number, opts)
		if err != nil {
			return nil, err
		}
		if page == nil {
			return nil, errors.New("github: review history returned a missing page")
		}

		for _, review := range page {
			if err := s.validateReview(repo, pull, review); err != nil {
				return nil, err
			}
		}

		reviews = append(reviews, page...)
		if response.NextPage == 0 {
			return reviews, nil
		}
		if response.NextPage <= opts.Page {
			return nil, errors.New("github: review history has invalid pagination")
		}

		opts.Page = response.NextPage
	}
}

func (s *Service) validateReview(repo *github.Repository, pull *github.PullRequest, review *github.PullRequestReview) error {
	pullPath := strings.Concat("repos/", repo.GetFullName(), "/pulls/", strconv.Itoa(pull.GetNumber()))
	expectedURL := strings.ToLower(s.client.Installation().BaseURL() + pullPath)
	reviewURL := strings.ToLower(review.GetPullRequestURL())
	reviewID := review.GetID()
	nodeID := review.GetNodeID()
	if reviewID <= 0 || strings.IsEmpty(nodeID) || reviewURL != expectedURL {
		return errors.New("github: review returned an incomplete or mismatched identity")
	}

	return nil
}

// ListAppReviewComments reads the complete inline discussion for a previously
// authenticated App review. Replies and comments from other authors are excluded.
func (s *Service) ListAppReviewComments(ctx context.Context, repo *github.Repository, pull *github.PullRequest, review *github.PullRequestReview) ([]*github.PullRequestComment, error) {
	if err := s.validateReview(repo, pull, review); err != nil {
		return nil, err
	}

	pullRequests := s.client.Installation().PullRequests
	owner := repo.GetOwner().GetLogin()
	name := repo.GetName()
	number := pull.GetNumber()
	reviewID := review.GetID()
	var comments []*github.PullRequestComment
	opts := &github.ListOptions{PerPage: api.PageSize}

	for {
		page, response, err := pullRequests.ListReviewComments(ctx, owner, name, number, reviewID, opts)
		if err != nil {
			return nil, err
		}
		if page == nil {
			return nil, errors.New("github: review comments returned a missing page")
		}

		for _, comment := range page {
			root, err := isAppReviewRoot(review, comment)
			if err != nil {
				return nil, err
			}
			if root {
				comments = append(comments, comment)
			}
		}

		if response.NextPage == 0 {
			return comments, nil
		}
		if response.NextPage <= opts.Page {
			return nil, errors.New("github: review comments have invalid pagination")
		}
		opts.Page = response.NextPage
	}
}

func isAppReviewRoot(review *github.PullRequestReview, comment *github.PullRequestComment) (bool, error) {
	commentID := comment.GetID()
	parentID := comment.GetPullRequestReviewID()
	commentURL := strings.ToLower(comment.GetPullRequestURL())
	reviewURL := strings.ToLower(review.GetPullRequestURL())
	if commentID <= 0 || parentID != review.GetID() || commentURL != reviewURL {
		return false, errors.New("github: review comment returned an incomplete or mismatched identity")
	}

	author := comment.GetUser()
	reviewAuthorID := review.GetUser().GetID()
	sameApp := reviewAuthorID > 0 && author.GetID() == reviewAuthorID && author.GetType() == userBot
	return comment.GetInReplyTo() == 0 && sameApp && !strings.IsEmpty(comment.GetBody()), nil
}
