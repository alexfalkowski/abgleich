package assessment

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/encoding/json"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/bluekeyes/go-gitdiff/gitdiff"
)

type severity string

const (
	severityP0 severity = "P0"
	severityP1 severity = "P1"
	severityP2 severity = "P2"
	severityP3 severity = "P3"
)

// String returns the severity identifier used in review output.
func (s severity) String() string {
	return string(s)
}

type reviewResult struct {
	// Complete reports whether the model finished the review. A missing value invalidates the result.
	Complete *bool `json:"complete"`

	// Overview supplies the required narrative for the review body.
	Overview string `json:"overview"`

	// Findings lists the issues raised by the model. A review with no issues must supply an empty array.
	Findings []reviewFinding `json:"findings"`

	// Cleared lists earlier blockers the model reports as fixed.
	Cleared []clearedFinding `json:"cleared_findings"`
}

type clearedFinding struct {
	// ID identifies the earlier blocker the model considers fixed.
	ID string `json:"id"`

	// Reason explains why the earlier finding no longer applies.
	Reason string `json:"reason"`
}

type reviewFinding struct {
	// Title summarizes the problem for the review and any inline comment.
	Title string `json:"title"`

	// Severity ranks the finding from P0 to P3 and helps determine whether it blocks approval.
	Severity severity `json:"severity"`

	// Trigger describes the conditions that expose the problem.
	Trigger string `json:"trigger"`

	// Impact explains the consequences when those conditions occur.
	Impact string `json:"impact"`

	// Fix suggests how to address the problem.
	Fix string `json:"fix"`

	// Path must match GitHub's changed filename for inline placement.
	Path string `json:"path"`

	// ID links an earlier finding or holds the identifier assigned to a new blocker.
	ID string `json:"previous_id,omitempty"`

	// Side selects the base (LEFT) or head (RIGHT) version of the diff.
	Side github.DiffSide `json:"side"`

	// Line gives the one-based location on the selected side.
	Line int `json:"line"`

	// ReviewID links a carried blocker to its original review and comes from authenticated history.
	ReviewID int64 `json:"-"`
}

// canPlaceInline reports whether the finding's location is present on the requested side of GitHub's patch.
// Missing patches and uncertain locations keep the finding in the overview.
func (f *reviewFinding) canPlaceInline(files []*github.CommitFile) bool {
	if f.Line <= 0 || (f.Side != github.DiffLeft && f.Side != github.DiffRight) {
		return false
	}

	for _, file := range files {
		if file.GetFilename() == f.Path {
			return patchContainsLine(file.GetPatch(), f.Line, f.Side)
		}
	}
	return false
}

func patchContainsLine(patch string, lineNumber int, side github.DiffSide) bool {
	// GitHub supplies hunks only; the parser requires file headers.
	files, _, err := gitdiff.Parse(strings.NewReader("--- a/file\n+++ b/file\n" + patch))
	if err != nil {
		return false
	}

	line := int64(lineNumber)
	for _, file := range files {
		for _, fragment := range file.TextFragments {
			start, count := fragment.NewPosition, fragment.NewLines
			if side == github.DiffLeft {
				start, count = fragment.OldPosition, fragment.OldLines
			}
			if line >= start && line < start+count {
				return true
			}
		}
	}
	return false
}

func parseResult(text string) (*reviewResult, error) {
	var result reviewResult
	if err := json.Unmarshal(strings.Bytes(text), &result); err != nil {
		return nil, errors.New("review: invalid result JSON")
	}

	if strings.IsEmpty(strings.TrimSpace(result.Overview)) || result.Findings == nil || result.Complete == nil {
		return nil, errors.New("review: result requires an overview, findings array, and completion boolean")
	}

	for _, finding := range result.Findings {
		switch finding.Severity {
		case severityP0, severityP1, severityP2, severityP3:
		default:
			return nil, errors.New("review: finding requires a severity from P0 to P3")
		}
		for _, field := range []string{finding.Title, finding.Trigger, finding.Impact, finding.Fix} {
			if strings.IsEmpty(strings.TrimSpace(field)) {
				return nil, errors.New("review: finding requires a title, trigger, impact, and fix")
			}
		}
	}

	return &result, nil
}
