package history

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// Previous holds the authenticated blocker history for one attempt.
type Previous struct {
	latest      *github.PullRequestReview
	snapshot    *Snapshot
	assessments []*github.PullRequestReview
}

// ReadPrevious authenticates the feature's history and checks the latest
// follow-up record before the workflow collects source.
func (s Session) ReadPrevious(ctx context.Context, view View) (Previous, error) {
	assessments, err := s.assessments(ctx, view)
	if err != nil {
		return Previous{}, err
	}

	latest := latestAssessment(assessments)

	snapshot, err := s.snapshot(latest)
	if err != nil {
		return Previous{}, err
	}

	return Previous{assessments: assessments, latest: latest, snapshot: snapshot}, nil
}

func (s Session) authenticatedAssessments(ctx context.Context, reviews []*github.PullRequestReview) ([]*github.PullRequestReview, error) {
	var candidates []*github.PullRequestReview
	for _, review := range reviews {
		if s.assessmentCandidate(review) {
			candidates = append(candidates, review)
		}
	}

	return s.github.AppReviews(ctx, candidates)
}

func (s Session) snapshot(review *github.PullRequestReview) (*Snapshot, error) {
	state := github.ReviewState(review.GetState())
	if review == nil || state == github.ReviewDismissed {
		return nil, nil
	}

	snapshot := decodeSnapshot(review.GetBody())
	marker := reviewThreadMarker.FindString(review.GetBody())
	if !s.matchesSnapshot(review, snapshot, marker) {
		if isPartialMarker(marker) && state == github.ReviewChangesRequested {
			return nil, ErrPartialBlockersUnavailable
		}
		if state == github.ReviewChangesRequested {
			return nil, ErrBlockersUnavailable
		}
		return nil, nil
	}

	for index := range snapshot.Blockers {
		if snapshot.Blockers[index].ReviewID == 0 {
			snapshot.Blockers[index].ReviewID = review.GetID()
		}
	}
	return snapshot, nil
}

func (s Session) matchesSnapshot(review *github.PullRequestReview, snapshot *Snapshot, marker string) bool {
	if snapshot == nil || snapshot.HeadSHA != review.GetCommitID() {
		return false
	}

	completeMarker := s.resultMarkerAt(snapshot.HeadSHA, snapshot.BaseSHA)
	matchesComplete := marker == completeMarker
	hasBlockers := len(snapshot.Blockers) > 0

	return matchesComplete || (hasBlockers && marker == PartialMarker(completeMarker))
}

func (s Session) assessmentCandidate(review *github.PullRequestReview) bool {
	marker := reviewThreadMarker.FindStringSubmatch(review.GetBody())
	if len(marker) != 2 || marker[1] != s.feature {
		return false
	}

	switch github.ReviewState(review.GetState()) {
	case github.ReviewDismissed, github.ReviewApproved, github.ReviewChangesRequested:
		return true
	case github.ReviewCommented:
		return !isPartialMarker(marker[0])
	default:
		return false
	}
}

// CheckPrevious compares the current authenticated history, dismissals, and finding text
// with the evidence already collected for this attempt. A reason ends the attempt.
func (s Session) CheckPrevious(ctx context.Context, view View, previous Previous, followup *Followup) (string, error) {
	authored, err := s.assessments(ctx, view)
	if err != nil {
		return strings.Empty, err
	}
	if !sameAssessment(previous.latest, latestAssessment(authored)) {
		return "The App review history changed. Findings from this attempt were discarded.", nil
	}
	if !followup.IsVerification() {
		return strings.Empty, nil
	}

	previous.assessments = authored
	current, err := s.ReadFollowup(ctx, previous)
	if err != nil {
		return strings.Empty, err
	}
	if !slices.Equal(current.References, followup.References) {
		return "Earlier finding dismissals changed. Findings from this attempt were discarded.", nil
	}
	if !slices.Equal(current.Blockers, followup.Blockers) {
		return "Earlier finding text changed or became unavailable. Findings from this attempt were discarded.", nil
	}
	return strings.Empty, nil
}

func latestAssessment(reviews []*github.PullRequestReview) *github.PullRequestReview {
	if len(reviews) == 0 {
		return nil
	}
	return reviews[len(reviews)-1]
}

func sameAssessment(previous, current *github.PullRequestReview) bool {
	return previous.GetID() == current.GetID() && previous.GetState() == current.GetState() &&
		previous.GetCommitID() == current.GetCommitID() && previous.GetBody() == current.GetBody()
}
