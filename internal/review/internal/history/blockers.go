package history

import (
	"crypto/sha256"
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// Reference identifies an earlier finding by the digest of its visible text.
type Reference struct {
	// ID is the stable finding identity used in follow-up reviews.
	ID string `json:"previous_id"`
	// Digest authenticates the exact visible finding text against the stored record.
	Digest string `json:"digest"`
	// ReviewID identifies the original review. Zero identifies the review storing this reference.
	ReviewID int64 `json:"review_id,omitempty"`
	// Inline selects review comments as the original location.
	Inline bool `json:"inline,omitempty"`
}

// Blocker carries an earlier finding into a follow-up.
type Blocker struct {
	// ID is the stable finding identity used in follow-up reviews.
	ID string `json:"previous_id"`
	// Evidence contains intact original finding text, when available.
	Evidence string `json:"evidence,omitempty"`
	// ReviewID identifies the original review. Zero indicates missing evidence.
	ReviewID int64 `json:"-"`
}

// FindingDigest fingerprints the displayed finding so edited evidence can be detected.
func FindingDigest(body string) string {
	return fmt.Sprintf("%x", sha256.Sum256([]byte(strings.TrimSpace(body))))
}

// ReadFollowup collects unresolved findings from the latest authenticated
// record. Only an authorized reaction on the original inline finding dismisses it.
func (s Session) ReadFollowup(ctx context.Context, previous Previous) (*Followup, error) {
	if previous.snapshot == nil {
		return nil, nil
	}

	// An unavailable original comment leaves its blocker unresolved.
	comments, _ := s.readInlineComments(ctx, previous)
	return s.followup(ctx, previous, comments)
}

func (s Session) followup(ctx context.Context, previous Previous, comments map[int64][]*github.PullRequestComment) (*Followup, error) {
	snapshot := previous.snapshot
	followup := &Followup{
		ReviewID: previous.latest.GetID(), HeadSHA: snapshot.HeadSHA, BaseSHA: snapshot.BaseSHA,
		Blockers: make([]Blocker, 0, len(snapshot.Blockers)),
	}
	reviewBodies := make(map[int64]string, len(previous.assessments))
	for _, review := range previous.assessments {
		reviewBodies[review.GetID()] = review.GetBody()
	}

	for _, ref := range snapshot.Blockers {
		blocker := Blocker{ID: ref.ID}
		if ref.Inline {
			comment := inlineComment(ref, comments[ref.ReviewID])
			evidence, dismissed, err := s.readInlineEvidence(ctx, comment)
			if err != nil {
				return nil, err
			}
			if dismissed {
				followup.hasDismissals = true
				continue
			}
			blocker.Evidence = evidence
		} else {
			blocker.Evidence = overviewEvidence(ref, reviewBodies[ref.ReviewID])
		}
		if !strings.IsEmpty(blocker.Evidence) {
			blocker.ReviewID = ref.ReviewID
		}
		followup.Blockers = append(followup.Blockers, blocker)
		followup.References = append(followup.References, ref)
	}
	return followup, nil
}

func (s Session) readInlineComments(ctx context.Context, previous Previous) (map[int64][]*github.PullRequestComment, error) {
	comments := make(map[int64][]*github.PullRequestComment)
	for _, ref := range previous.snapshot.Blockers {
		if ref.Inline && !strings.IsEmpty(ref.Digest) {
			comments[ref.ReviewID] = nil
		}
	}
	var failures error
	for _, review := range previous.assessments {
		id := review.GetID()
		if _, needed := comments[id]; needed {
			roots, err := s.github.ListAppReviewComments(ctx, s.repository, s.pull, review)
			if err != nil {
				failures = errors.Join(failures, err)
				continue
			}
			comments[id] = roots
		}
	}
	return comments, failures
}

func (s Session) readInlineEvidence(ctx context.Context, comment *github.PullRequestComment) (string, bool, error) {
	if comment == nil {
		return strings.Empty, false, nil
	}
	dismissed, err := s.github.HasAuthorizedThumbsDown(ctx, s.repository, comment)
	return strings.TrimSpace(comment.GetBody()), dismissed, err
}

func inlineComment(ref Reference, comments []*github.PullRequestComment) *github.PullRequestComment {
	for _, comment := range comments {
		if FindingDigest(comment.GetBody()) == ref.Digest {
			return comment
		}
	}
	return nil
}

func overviewEvidence(ref Reference, body string) string {
	_, tail, found := strings.Cut(body, "\n<!-- abgleich:finding:"+ref.ID+" -->\n")
	if !found {
		return strings.Empty
	}
	evidence, _, found := strings.Cut(tail, "\n<!-- /abgleich:finding:"+ref.ID+" -->")
	if !found || FindingDigest(evidence) != ref.Digest {
		return strings.Empty
	}
	return strings.TrimSpace(evidence)
}
