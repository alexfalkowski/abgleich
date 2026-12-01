package assessment

import (
	"crypto/sha256"
	"fmt"
	"maps"

	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

func (i Input) snapshot(findings []reviewFinding, references map[string]history.Reference, unverified []string) *history.Snapshot {
	snapshot := &history.Snapshot{HeadSHA: i.HeadSHA, BaseSHA: i.BaseSHA}
	previous := make(map[string]history.Reference)
	if i.Followup != nil {
		for _, ref := range i.Followup.References {
			previous[ref.ID] = ref
		}
	}
	for _, finding := range findings {
		if !strings.IsEmpty(finding.ID) {
			ref, carried := previous[finding.ID]
			if !carried {
				ref = references[finding.ID]
			}
			snapshot.Blockers = append(snapshot.Blockers, ref)
		}
	}
	for _, id := range unverified {
		snapshot.Blockers = append(snapshot.Blockers, previous[id])
	}
	return snapshot
}

func (r *reviewReply) reconcileFindings(result *reviewResult, seed string) {
	previous := make(map[string]int64)
	if r.Followup != nil {
		// A redelivered request must assign new findings fresh IDs after each assessment.
		seed = fmt.Sprintf("%s\n%d", seed, r.Followup.ReviewID)
		for _, blocker := range r.Followup.Blockers {
			previous[blocker.ID] = blocker.ReviewID
		}
	}

	references := r.linkPreviousFindings(result, previous, seed)
	r.Cleared = matchClearances(result.Cleared, previous, references)
	*result.Complete = *result.Complete && len(previous) == 0
	if !*result.Complete || len(r.Missing) > 0 {
		for _, finding := range r.Cleared {
			previous[finding.ID] = 0
		}
		r.Cleared = nil
	}
	r.Unverified = slices.Sorted(maps.Keys(previous))
}

func matchClearances(cleared []clearedFinding, previous map[string]int64, references map[string]int) []clearedFinding {
	var matched []clearedFinding
	for _, finding := range cleared {
		if previous[finding.ID] > 0 && references[finding.ID] == 1 && !strings.IsEmpty(strings.TrimSpace(finding.Reason)) {
			matched = append(matched, finding)
			delete(previous, finding.ID)
		}
	}
	return matched
}

func (r *reviewReply) linkPreviousFindings(result *reviewResult, previous map[string]int64, seed string) map[string]int {
	// A reference is usable only when the model accounted for it exactly once.
	references := make(map[string]int)
	used := make(map[string]bool, len(previous)+len(result.Findings))
	for id := range previous {
		used[id] = true
	}
	for _, finding := range result.Findings {
		references[finding.ID]++
	}
	for _, finding := range result.Cleared {
		references[finding.ID]++
	}

	for index := range result.Findings {
		finding := &result.Findings[index]
		id := finding.ID
		finding.ID = strings.Empty

		if finding.Severity == severityP3 {
			continue
		}

		if origin := previous[id]; origin > 0 && references[id] == 1 {
			finding.ID = id
			finding.ReviewID = origin
			delete(previous, id)
			continue
		}
		if !r.Followup.IsVerification() || finding.Severity != severityP2 {
			finding.ID = newFindingID(seed, index, used)
		}
	}
	return references
}

func newFindingID(seed string, index int, used map[string]bool) string {
	for attempt := 0; ; attempt++ {
		digest := sha256.Sum256(fmt.Appendf(nil, "%s\n%d\n%d", seed, index, attempt))
		id := fmt.Sprintf("F-%x", digest[:8])
		if !used[id] {
			used[id] = true
			return id
		}
	}
}
