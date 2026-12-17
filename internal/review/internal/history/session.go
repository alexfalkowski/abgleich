package history

import (
	"crypto/sha256"
	"encoding/hex"
	"regexp"
	"strconv"

	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// Partial reviews retain feature identity for verdicts and thread maintenance.
// Their markers do not match successful results during deduplication.
var reviewThreadMarker = regexp.MustCompile(`(?m)^<!-- abgleich:([a-z]+):v2:(?:partial:)?[a-f0-9]{64} -->$`)

// NewSession binds history to the PR snapshot and review feature. Each Read uses fresh history.
func NewSession(service github.Service, repository *github.Repository, pull *github.PullRequest, feature string) Session {
	return Session{github: service, repository: repository, pull: pull, feature: feature}
}

// Session reads and authenticates persisted review results for a feature and PR.
type Session struct {
	github     github.Service
	repository *github.Repository
	pull       *github.PullRequest
	feature    string
}

// Feature returns the namespace of a full or partial result marker.
// Callers must authenticate the enclosing review before trusting the namespace.
func Feature(body string) string {
	match := reviewThreadMarker.FindStringSubmatch(body)
	if len(match) == 2 {
		return match[1]
	}
	return strings.Empty
}

// View holds the native history and any assessments authenticated during one read.
type View struct {
	matchingBlockers *Snapshot
	reviews          []*github.PullRequestReview
	authenticated    []*github.PullRequestReview
	authChecked      bool
}

// Read looks for a reusable result using fresh native reviews and the caller's
// freshly authorized discussion history. The view is valid for this check only.
func (s Session) Read(ctx context.Context, comments []*github.IssueComment) (bool, View, error) {
	reviews, err := s.github.ListReviews(ctx, s.repository, s.pull)
	if err != nil {
		return false, View{}, err
	}
	reuse, view, err := s.ReadResults(ctx, comments, reviews)
	if err != nil || view.matchingBlockers == nil {
		return reuse, view, err
	}

	previous := Previous{latest: latestAssessment(view.authenticated), snapshot: view.matchingBlockers, assessments: view.authenticated}
	inline, readErr := s.readInlineComments(ctx, previous)
	followup, err := s.followup(ctx, previous, inline)
	if err != nil || followup.hasDismissals {
		return false, view, err
	}

	// Reuse requires knowing that none of the original findings was dismissed.
	return readErr == nil, view, readErr
}

// ReadResults checks reuse at admission using shared review history. A matching
// request for changes with saved blockers goes to the worker to check dismissals.
func (s Session) ReadResults(ctx context.Context, comments []*github.IssueComment, reviews []*github.PullRequestReview) (bool, View, error) {
	marker := s.ResultMarker()
	markerLine := "\n" + marker
	legacy := s.github.LatestAppComment(comments, func(body string) bool {
		return strings.Contains(body, markerLine)
	})
	history := View{reviews: reviews}

	if legacy == nil && !containsResult(reviews, marker) {
		return false, history, nil
	}

	authored, err := s.authenticatedAssessments(ctx, reviews)
	if err != nil {
		return false, View{}, err
	}

	history.authenticated, history.authChecked = authored, true

	latest := latestAssessment(authored)
	if legacy != nil && (latest == nil || latest.GetSubmittedAt().Before(legacy.GetCreatedAt().Time)) {
		return true, history, nil
	}
	if !strings.Contains(latest.GetBody(), "\n"+marker) {
		return false, history, nil
	}
	if github.ReviewState(latest.GetState()) != github.ReviewChangesRequested {
		return true, history, nil
	}

	// An authorized dismissal can change the result without a revision change.
	// Reviews without a usable blocker record keep their existing reuse behavior.
	history.matchingBlockers, _ = s.snapshot(latest)
	return history.matchingBlockers == nil, history, nil
}

func (s Session) assessments(ctx context.Context, history View) ([]*github.PullRequestReview, error) {
	if history.authChecked {
		return history.authenticated, nil
	}
	return s.authenticatedAssessments(ctx, history.reviews)
}

func containsResult(reviews []*github.PullRequestReview, marker string) bool {
	for _, review := range reviews {
		if strings.Contains(review.GetBody(), "\n"+marker) {
			return true
		}
	}
	return false
}

// ResultMarker identifies a completed result for the session's reviewed revisions.
func (s Session) ResultMarker() string {
	return s.resultMarkerAt(s.pull.GetHead().GetSHA(), s.pull.GetBase().GetSHA())
}

func (s Session) resultMarkerAt(headSHA, baseSHA string) string {
	identity := strings.Join("\n",
		s.feature,
		strings.ToLower(s.repository.GetFullName()),
		strconv.Itoa(s.pull.GetNumber()),
		s.pull.GetNodeID(),
		headSHA,
		baseSHA,
	)
	digest := sha256.Sum256(strings.Bytes(identity))
	return markdown.ResultMarker(s.feature, 2, hex.EncodeToString(digest[:]))
}

// PartialMarker records a result that still blocks changes and permits a retry.
func PartialMarker(marker string) string {
	return strings.ReplaceAll(marker, ":v2:", ":v2:partial:")
}

func isPartialMarker(marker string) bool {
	return strings.Contains(marker, ":v2:partial:")
}
