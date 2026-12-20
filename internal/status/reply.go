package status

import (
	"embed"
	"text/template"

	"github.com/alexfalkowski/abgleich/internal/automerge"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/time"
)

//go:embed status.md.tmpl
var statusTemplates embed.FS

var statusTemplate = template.Must(template.ParseFS(statusTemplates, "status.md.tmpl"))

// Reply holds the observed assessment and display values for a status comment.
// CheckedAt is formatted in UTC, and RequestID identifies the request comment.
type Reply struct {
	// Emoji highlights the decision without replacing its text.
	Emoji string

	// AutoMerge displays whether GitHub auto-merge is enabled at the observed snapshot.
	AutoMerge string

	// SHA identifies the validated head commit associated with the assessment.
	SHA string

	// CheckedAt records the assessment time formatted in UTC.
	CheckedAt string

	// Assessment supplies the observed automation policy and its explanation.
	Assessment automerge.Assessment

	// Reviews is empty when this worker has no pending reviews for the PR.
	Reviews []Review

	// RequestID links the reply to the authorizing status command comment.
	RequestID int64
}

// Review describes one pending review at the time of the status check.
type Review struct {
	// Elapsed includes time spent queued and waiting for retries.
	Elapsed string

	// Progress supplies the review title, stage, and original request link.
	commands.Progress
}

func reply(assessment automerge.Assessment, pull *github.PullRequest, requestID int64, checkedAt time.Time, reviews []commands.Progress) Reply {
	var autoMerge string
	if pull.GetAutoMerge() != nil {
		autoMerge = "Enabled"
	} else {
		autoMerge = "Disabled"
	}

	var emoji string
	switch {
	case assessment.Decision == automerge.DecisionUnavailable:
		emoji = "❓"
	case assessment.Decision == automerge.DecisionReadyToMerge, assessment.Decision == automerge.DecisionBranchCurrent:
		emoji = "✅"
	case assessment.Decision == automerge.DecisionBranchBehind:
		emoji = "🔄"
	case assessment.Action.IsDefined():
		emoji = "▶️"
	default:
		emoji = "⏸️"
	}

	rows := make([]Review, len(reviews))
	for i, review := range reviews {
		rows[i] = Review{
			Progress: review,
			Elapsed:  checkedAt.Sub(review.QueuedAt).Truncate(time.Second.Duration()).String(),
		}
	}

	return Reply{
		Reviews:    rows,
		Assessment: assessment,
		Emoji:      emoji,
		AutoMerge:  autoMerge,
		SHA:        pull.GetHead().GetSHA(),
		CheckedAt:  checkedAt.UTC().Format("2006-01-02 15:04:05 UTC"),
		RequestID:  requestID,
	}
}
