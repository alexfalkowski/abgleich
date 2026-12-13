package github

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/review"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// ReviewEvent aliases [review.Event].
type ReviewEvent = review.Event

// ReviewState aliases [review.State].
type ReviewState = review.State

// ReviewThread aliases [review.Thread].
type ReviewThread = review.Thread

// PullRequestReviewAuthorsRequest aliases [review.PullRequestReviewAuthorsRequest].
type PullRequestReviewAuthorsRequest = review.PullRequestReviewAuthorsRequest

// ReviewThreadRequest aliases [review.ThreadRequest].
type ReviewThreadRequest = review.ThreadRequest

// ReviewThreadsRequest aliases [review.ThreadsRequest].
type ReviewThreadsRequest = review.ThreadsRequest

// ResolveReviewThreadRequest aliases [review.ResolveReviewThreadRequest].
type ResolveReviewThreadRequest = review.ResolveReviewThreadRequest

// ReviewComment re-exports [review.Comment].
const ReviewComment = review.Comment

// ReviewApprove re-exports [review.Approve].
const ReviewApprove = review.Approve

// ReviewRequestChanges re-exports [review.RequestChanges].
const ReviewRequestChanges = review.RequestChanges

// ReviewCommented re-exports [review.Commented].
const ReviewCommented = review.Commented

// ReviewApproved re-exports [review.Approved].
const ReviewApproved = review.Approved

// ReviewChangesRequested re-exports [review.ChangesRequested].
const ReviewChangesRequested = review.ChangesRequested

// ReviewDismissed re-exports [review.Dismissed].
const ReviewDismissed = review.Dismissed

// DiffSide selects the base or head side of a pull request patch.
type DiffSide string

// String returns the side value used for inline review placement.
func (s DiffSide) String() string {
	return string(s)
}

// IsDefined reports whether a diff side is present, without validating its value.
func (s DiffSide) IsDefined() bool {
	return !strings.IsEmpty(s.String())
}

// DiffLeft places a finding on the base side of a pull request patch.
const DiffLeft DiffSide = "LEFT"

// DiffRight places a finding on the head side of a pull request patch.
const DiffRight DiffSide = "RIGHT"
