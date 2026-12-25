package history

import (
	"encoding/base64"

	"github.com/alexfalkowski/go-service/v4/encoding/json"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
)

const snapshotPrefix = "<!-- abgleich:followup:v1:"

// ErrPartialBlockersUnavailable means a partial request for changes cannot be safely revisited.
var ErrPartialBlockersUnavailable = errors.New("review: partial review blocker record unavailable")

// ErrBlockersUnavailable means a focused follow-up lacks its earlier blocker record.
var ErrBlockersUnavailable = errors.New("review: earlier blocker record unavailable")

// Snapshot is the blocker record persisted in a review body.
type Snapshot struct {
	// HeadSHA pins the reviewed head revision.
	HeadSHA string `json:"head"`
	// BaseSHA pins the reviewed base revision.
	BaseSHA string `json:"base"`
	// Blockers identifies unresolved findings without duplicating their text.
	Blockers []Reference `json:"blockers"`
}

// Stored v1 records can include the former patch and source fingerprints.
type snapshotRecord struct {
	// Snapshot holds the revisions and blocker references used by current reviews.
	Snapshot

	// Patches accepts legacy patch fingerprints when decoding older v1 records.
	Patches json.RawMessage `json:"patches"`

	// Sources accepts legacy source fingerprints when decoding older v1 records.
	Sources json.RawMessage `json:"sources"`
}

// Followup supplies authenticated earlier findings to the model.
type Followup struct {
	// HeadSHA identifies the head of the latest assessment.
	HeadSHA string `json:"previous_head"`
	// BaseSHA identifies the base of the latest assessment.
	BaseSHA string `json:"previous_base"`
	// Blockers contains the earlier findings and any intact evidence.
	Blockers []Blocker `json:"open_blockers"`
	// References records the unresolved finding identities for carry-forward.
	References []Reference `json:"-"`
	// ReviewID identifies the authenticated assessment so a retry can assign fresh finding IDs.
	ReviewID      int64 `json:"-"`
	hasDismissals bool
}

// HasBlockers reports whether the follow-up has unresolved blockers to verify.
func (f *Followup) HasBlockers() bool { return f != nil && len(f.References) > 0 }

// IsVerification reports whether the earlier assessment recorded blockers.
func (f *Followup) IsVerification() bool {
	return f != nil && (f.HasBlockers() || f.hasDismissals)
}

func decodeSnapshot(body string) *Snapshot {
	_, tail, found := strings.Cut(body, "\n"+snapshotPrefix)
	if !found {
		return nil
	}

	marker, _, _ := strings.Cut(tail, "\n")
	encoded := strings.TrimSuffix(marker, " -->")
	if encoded == marker {
		return nil
	}

	raw, err := base64.RawStdEncoding.DecodeString(encoded)
	if err != nil {
		return nil
	}

	var record snapshotRecord
	if err := json.Unmarshal(raw, &record); err != nil || strings.IsEmpty(record.HeadSHA) || strings.IsEmpty(record.BaseSHA) {
		return nil
	}
	return &record.Snapshot
}

// Encode serializes the record in the existing versioned review body format.
func (snapshot *Snapshot) Encode() (string, error) {
	raw, err := json.Marshal(snapshot)
	if err != nil {
		return strings.Empty, err
	}
	return snapshotPrefix + base64.RawStdEncoding.EncodeToString(raw) + " -->", nil
}
