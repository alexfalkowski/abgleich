package assessment

import (
	"fmt"

	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/go-service/v3/strings"
)

type reviewReply struct {
	// Snapshot records the reviewed revisions and unresolved blockers for later reviews.
	Snapshot *history.Snapshot

	// Followup supplies the previous assessment used to verify earlier blockers.
	Followup *history.Followup

	// Completion pairs the decoded overview with the provider, model, and token usage.
	Completion *ai.Completion

	// Title names the review feature in the heading and request link.
	Title string

	// HeadSHA identifies the commit reviewed for this request.
	HeadSHA string

	// BaseSHA identifies the target revision used for comparison.
	BaseSHA string

	// Marker identifies the assessment and flags partial results for retry.
	Marker string

	// Assessment summarizes the outcome before any cross-feature approval checks.
	Assessment string

	// Decision explains the final verdict, including any reason for withholding approval.
	Decision string

	// Event selects the native GitHub action when the review is submitted.
	Event github.ReviewEvent

	// Comments contains the draft inline comments sent with the review.
	Comments []*github.DraftReviewComment

	// InlineFindings lists the blockers summarized in the body and explained inline.
	InlineFindings []reviewFinding

	// Findings holds carried blockers and new blockers that could not be placed inline.
	Findings []reviewFinding

	// Advisories contains new P2 findings raised while verifying earlier blockers.
	Advisories []reviewFinding

	// LowSeverity groups P3 findings that do not block approval.
	LowSeverity []reviewFinding

	// Cleared lists earlier blockers verified as fixed in a complete review.
	Cleared []clearedFinding

	// Unverified lists earlier blocker IDs that still need verification.
	Unverified []string

	// Sources lists the repository and external text inspected during the review.
	Sources []string

	// Missing lists unavailable patches or required source that prevent approval.
	Missing []string

	// External describes gaps in optional dependency or reference material.
	External []string

	// Binary lists confirmed binary files excluded from text review.
	Binary []string

	// RequestID links the review to the comment that authorized it.
	RequestID int64
}

// Input contains the evidence and provenance used to build one review.
type Input struct {
	// Source records which text the worker could supply to the model.
	Source sources.Report

	// Completion includes the model response and its actual provider usage.
	Completion *ai.Completion

	// Followup contains previously authenticated blockers, if any.
	Followup *history.Followup

	// Title labels the review feature in GitHub.
	Title string

	// HeadSHA identifies the revision on which findings are placed.
	HeadSHA string

	// BaseSHA identifies the compared target revision.
	BaseSHA string

	// Marker identifies a completed result for these revisions and this feature.
	Marker string

	// Files contains the complete changed-file listing used for inline placement.
	Files []*github.CommitFile

	// RequestID identifies the maintainer comment that authorized the review.
	RequestID int64
}

// Draft holds a review verdict and the data needed to render the native request.
type Draft struct {
	reply reviewReply
}

// NewDraft validates the result, reconciles prior findings, and builds a draft
// using the model response and independently collected source evidence.
func NewDraft(input Input) (*Draft, error) {
	result, err := parseResult(input.Completion.Text)
	if err != nil {
		return nil, err
	}

	// Preserve provider provenance while rendering only the decoded overview.
	output := *input.Completion
	output.Text = result.Overview
	draft := &Draft{reply: reviewReply{
		Completion: &output,
		Title:      input.Title,
		Missing:    input.Source.Missing,
		Sources:    input.Source.Inspected,
		External:   input.Source.External,
		Binary:     input.Source.Binary,
		HeadSHA:    input.HeadSHA,
		BaseSHA:    input.BaseSHA,
		RequestID:  input.RequestID,
		Followup:   input.Followup,
	}}
	reply := &draft.reply
	if len(input.Files) == 0 {
		reply.Missing = append(reply.Missing, "GitHub returned no changed files.")
	}

	reply.reconcileFindings(result, fmt.Sprintf("%s\n%d", input.Marker, reply.RequestID))
	references, err := reply.placeFindings(result.Findings, input.Files)
	if err != nil {
		return nil, err
	}

	reply.assess(result)

	if reply.Event != github.ReviewComment {
		reply.Marker = input.Marker
		if !*result.Complete || len(reply.Missing) > 0 {
			reply.Marker = history.PartialMarker(reply.Marker)
		}
		reply.Snapshot = input.snapshot(result.Findings, references, reply.Unverified)
	}

	return draft, nil
}

// Approves reports whether the draft would approve the changes.
func (d *Draft) Approves() bool {
	return d.reply.Event == github.ReviewApprove
}

// WithholdApproval changes the draft's event from approval to comment when
// another feature still requests changes. The assessment remains reusable.
func (d *Draft) WithholdApproval() {
	d.reply.Event = github.ReviewComment
	d.reply.Decision = "Comment. Approval withheld because the other review still requests changes."
}

// Request renders the finalized draft as a native GitHub review request.
func (d *Draft) Request() (*github.PullRequestReviewRequest, error) {
	body, err := d.reply.body()
	if err != nil {
		return nil, err
	}
	return &github.PullRequestReviewRequest{
		Body: new(body), Comments: d.reply.Comments, Event: new(d.reply.Event.String()),
	}, nil
}

func (r *reviewReply) body() (string, error) {
	body, err := markdown.Render(reviewTemplates, "review.md.tmpl", r)
	if err != nil || r.Snapshot == nil {
		return body, err
	}

	const maxReviewWithSnapshot = 60_000
	snapshot, err := r.Snapshot.Encode()
	if err != nil {
		return strings.Empty, err
	}
	if len(body)+len(snapshot)+1 <= maxReviewWithSnapshot {
		return strings.Concat(body, snapshot, "\n"), nil
	}
	if r.Event == github.ReviewRequestChanges && !strings.Contains(r.Marker, ":v2:partial:") {
		// A retry must recognize that a blocker record was expected.
		marker := history.PartialMarker(r.Marker)
		body = strings.ReplaceAll(body, r.Marker, marker)
	}
	return body, nil
}

func (r *reviewReply) placeFindings(findings []reviewFinding, files []*github.CommitFile) (map[string]history.Reference, error) {
	references := make(map[string]history.Reference)
	for _, finding := range findings {
		if finding.Severity == severityP3 {
			r.LowSeverity = append(r.LowSeverity, finding)
			continue
		}
		if strings.IsEmpty(finding.ID) {
			r.Advisories = append(r.Advisories, finding)
			continue
		}
		if finding.ReviewID > 0 {
			r.Findings = append(r.Findings, finding)
			continue
		}

		body, err := markdown.Render(reviewTemplates, "finding.md.tmpl", finding)
		if err != nil {
			return nil, err
		}

		inline := finding.canPlaceInline(files)
		references[finding.ID] = history.Reference{ID: finding.ID, Digest: history.FindingDigest(body), Inline: inline}
		if !inline {
			r.Findings = append(r.Findings, finding)
			continue
		}

		r.InlineFindings = append(r.InlineFindings, finding)
		r.Comments = append(r.Comments, &github.DraftReviewComment{
			Path: new(finding.Path), Line: new(finding.Line), Side: new(finding.Side.String()),
			Body: new(body),
		})
	}
	return references, nil
}
