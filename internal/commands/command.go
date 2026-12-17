package commands

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// Handler owns a named command's authorization and action. The dispatcher supplies feedback.
// Handlers registered with [Dispatcher.RegisterConcurrent] must support overlapping calls.
type Handler interface {
	// Handle revalidates the comment, current permissions, and target state before
	// acting and observes cancellation. It returns nil for an accepted request,
	// [ErrDeclined] for a normal refusal, or the processing error on failure.
	Handle(ctx context.Context, event *github.IssueCommentEvent) error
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
