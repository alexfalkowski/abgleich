package history

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
)

// NoFindings denotes an approval-eligible review without findings.
const NoFindings = "No findings."

// LowSeverityFindings denotes an approval-eligible review with only P3 findings.
const LowSeverityFindings = "Low-severity findings."

// FixesVerified denotes a complete verification of previously saved blockers.
const FixesVerified = "Fixes verified."

// BlockersDismissed denotes a complete verification after maintainers dismissed every earlier blocker.
const BlockersDismissed = "Blockers dismissed."

// Legacy advisory-only assessments can still clear an earlier request for changes.
const legacyAdvisoryFindings = "Advisory findings."

// AssessmentLine renders the persisted assessment line used when interpreting
// authenticated reviews whose approval was withheld by another feature.
func AssessmentLine(assessment string) string {
	return "**Assessment:** " + assessment
}

// OtherFeatureBlocks reports whether another feature has an authenticated,
// unresolved request for changes, including features disabled since publication.
func (s Session) OtherFeatureBlocks(ctx context.Context, view View) (bool, error) {
	assessments, err := s.otherFeatureAssessments(ctx, view)
	if err != nil {
		return false, err
	}
	for _, review := range assessments {
		if github.ReviewState(review.GetState()) == github.ReviewChangesRequested {
			return true, nil
		}
	}
	return false, nil
}

// ReusesAggregateResult reports whether a feature was complete in the
// verification cycle that existed when the aggregate comment was created.
func (s Session) ReusesAggregateResult(ctx context.Context, view View, requestedAt time.Time) (bool, error) {
	authored, err := s.assessments(ctx, view)
	if err != nil {
		return false, err
	}
	latest := latestAssessment(authored)
	if !completeAssessment(latest) || !submittedBefore(latest, requestedAt) {
		return false, nil
	}
	if isVerificationAssessment(latest.GetBody()) {
		return true, nil
	}

	// Redelivery can see reviews submitted after the comment, including
	// coalesced individual reviews. Only earlier reviews can establish reuse.
	view.reviews = slices.DeleteFunc(slices.Clone(view.reviews), func(review *github.PullRequestReview) bool {
		return !submittedBefore(review, requestedAt)
	})
	assessments, err := s.otherFeatureAssessments(ctx, view)
	if err != nil {
		return false, err
	}
	for _, review := range assessments {
		if github.ReviewState(review.GetState()) == github.ReviewChangesRequested || isVerificationAssessment(review.GetBody()) {
			return true, nil
		}
	}
	return false, nil
}

func submittedBefore(review *github.PullRequestReview, requestedAt time.Time) bool {
	submitted := review.GetSubmittedAt()
	return !submitted.IsZero() && submitted.Before(requestedAt)
}

func (s Session) otherFeatureAssessments(ctx context.Context, view View) (map[string]*github.PullRequestReview, error) {
	var candidates []*github.PullRequestReview
	for _, review := range view.reviews {
		if name := Feature(review.GetBody()); !strings.IsEmpty(name) && name != s.feature {
			candidates = append(candidates, review)
		}
	}

	reviews, err := s.github.AppReviews(ctx, candidates)
	if err != nil {
		return nil, err
	}

	// Resolve each feature independently, including features no longer enabled.
	// Incomplete comments do not clear prior findings, including across revisions.
	// An approval-eligible assessment clears its feature even if another feature blocks approval.
	assessed := make(map[string]*github.PullRequestReview)
	for _, review := range slices.Backward(reviews) {
		name := Feature(review.GetBody())
		if assessed[name] != nil {
			continue
		}

		switch github.ReviewState(review.GetState()) {
		case github.ReviewChangesRequested, github.ReviewApproved, github.ReviewDismissed:
			assessed[name] = review
		case github.ReviewCommented:
			if isApprovalAssessment(review.GetBody()) {
				assessed[name] = review
			}
		}
	}
	return assessed, nil
}

func completeAssessment(review *github.PullRequestReview) bool {
	state := github.ReviewState(review.GetState())
	return state == github.ReviewApproved ||
		((state == github.ReviewCommented || state == github.ReviewDismissed) && isApprovalAssessment(review.GetBody()))
}

func isApprovalAssessment(body string) bool {
	return strings.Contains(body, "\n"+AssessmentLine(NoFindings)+"\n") ||
		strings.Contains(body, "\n"+AssessmentLine(LowSeverityFindings)+"\n") ||
		isVerificationAssessment(body) ||
		strings.Contains(body, "\n"+AssessmentLine(legacyAdvisoryFindings)+"\n")
}

func isVerificationAssessment(body string) bool {
	return strings.Contains(body, "\n"+AssessmentLine(FixesVerified)+"\n") ||
		strings.Contains(body, "\n"+AssessmentLine(BlockersDismissed)+"\n")
}
