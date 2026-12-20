package commands

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
)

// Handler owns a named command's authorization and action. The dispatcher supplies feedback.
// Handlers registered with [Dispatcher.RegisterConcurrent] must support overlapping calls.
type Handler interface {
	// Handle revalidates the comment, current permissions, and target state before
	// acting and observes cancellation. It returns nil for an accepted request,
	// [ErrDeclined] for a normal refusal, or the processing error on failure.
	Handle(ctx context.Context, event *github.IssueCommentEvent) error
}

// ProgressHandler exposes pending work to other commands on this worker.
type ProgressHandler interface {
	Handler

	// Progress returns a local snapshot for a GitHub pull request node ID.
	// It must be safe to call concurrently with deliveries and background work.
	Progress(pullID string) []Progress
}

// Progress describes outstanding work for one PR on this worker.
type Progress struct {
	// QueuedAt records when this worker accepted the request.
	QueuedAt time.Time

	// Title identifies the operation using fixed worker text.
	Title string

	// Stage describes the current activity using fixed worker text.
	Stage string

	// RequestID links the operation to its original comment.
	RequestID int64
}

// Parse returns the text after /ab and a single space.
// Surrounding whitespace is ignored; the remaining text is kept
// intact for exact command-name matching. Unrelated comments return an empty string.
func Parse(body string) string {
	prefix, name, _ := strings.Cut(strings.TrimSpace(body), " ")
	if prefix == "/ab" {
		return name
	}

	return strings.Empty
}
