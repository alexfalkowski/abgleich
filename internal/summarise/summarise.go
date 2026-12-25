package summarise

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/github"
)

// summaryTask groups a command comment with repository and PR snapshots for
// authorisation and revision checks throughout queued summary generation.
type summaryTask struct {
	repository     *github.Repository
	pullRequest    *github.PullRequest
	commandComment *github.IssueComment
}

// pullRequestDiff supplies PR metadata and every changed file to the context
// template, including patch text when GitHub provides it.
type pullRequestDiff struct {
	// Title gives the model the PR author's summary of the change.
	Title string

	// Description supplies the PR body as context for the patches.
	Description string

	// HeadSHA identifies the proposed revision being summarized.
	HeadSHA string

	// BaseSHA identifies the target revision used for comparison.
	BaseSHA string

	// Files includes every changed file, even when GitHub omits its patch.
	Files []changedFile
}

// changedFile retains file identity and status when GitHub provides no patch.
// An empty Patch renders that omission explicitly.
type changedFile struct {
	// Filename identifies the changed path reported by GitHub.
	Filename string

	// PreviousFilename preserves the original path when GitHub reports a rename.
	PreviousFilename string

	// Status describes how the path changed, including additions and deletions.
	Status string

	// Patch holds the diff text or an empty string when GitHub omits it.
	Patch string
}

// summaryComment ties generated text to the analysed head and command comment.
// The reply template escapes generated text and links CommandCommentID to the request.
type summaryComment struct {
	// Completion supplies the model, provider, and token usage for the details section.
	Completion *ai.Completion

	// HeadSHA identifies the commit covered by the summary.
	HeadSHA string

	// Text holds the summary after extracting any structured sections.
	Text string

	// Limits describes missing context reported by the model.
	Limits string

	// Changes lists the main changes extracted from the model response.
	Changes []string

	// Locations contains links to paths checked against GitHub's changed-file list.
	Locations []summaryLocation

	// CommandCommentID links the summary to the comment that requested it.
	CommandCommentID int64
}

// summaryLocation links an available changed-file patch to its explanation.
type summaryLocation struct {
	// Path must match a filename in the PR's changed-file list.
	Path string

	// URL points to the path at the head revision used for the summary.
	URL string

	// Description explains why the reader should inspect this location.
	Description string
}
