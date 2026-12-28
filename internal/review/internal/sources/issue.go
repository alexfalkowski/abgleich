package sources

import (
	"regexp"
	"strconv"

	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
)

var issueReference = regexp.MustCompile(`(?m)^((?:Closes|Refs) #([1-9][0-9]*))\s*(?:^AI-assisted-by:[^\n]*\s*)?\z`)

// IssueReference identifies both the issue and the PR's claim about it.
// Its zero value selects no issue.
type IssueReference struct {
	text   string
	number int
}

// ParseIssueReference extracts a Closes or Refs declaration from the PR description.
func ParseIssueReference(description string) IssueReference {
	match := issueReference.FindStringSubmatch(description)
	if match == nil {
		return IssueReference{}
	}
	number, err := strconv.Atoi(match[2])
	if err != nil {
		return IssueReference{}
	}
	return IssueReference{text: match[1], number: number}
}

// IsEmpty reports whether the request selected no issue.
func (ref IssueReference) IsEmpty() bool {
	return ref.number == 0
}

// ReadLinkedIssue reads the same-repository issue selected by a nonempty reference.
// A failed lookup records and returns an availability notice instead of issue text.
func (s *Session) ReadLinkedIssue(ctx context.Context, ref IssueReference) (string, *github.Issue) {
	label := "Linked issue: " + ref.text
	issue, err := s.github.GetIssue(ctx, s.repository, ref.number)
	if err != nil {
		return s.ExternalUnavailable(label), nil
	}

	s.Inspected(label)
	return ref.text, issue
}
