package pulumi

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
)

const appID = 15540

// NewService uses the GitHub service to access Pulumi check runs.
func NewService(service github.Service) *Service {
	return &Service{github: service}
}

// Service reads Pulumi stack updates through GitHub.
type Service struct {
	github github.Service
}

// FindUpdate returns the latest trusted check for stack at sha, or a zero Update
// when no check matches.
func (s *Service) FindUpdate(ctx context.Context, repo *github.Repository, sha, stack string) (Update, error) {
	checks, err := s.github.ListCheckRuns(ctx, repo, sha)
	if err != nil {
		return Update{}, err
	}

	name := strings.Concat(stack, " - Update")
	var selected *github.CheckRun
	for _, check := range checks {
		isUpdate := check.GetName() == name && check.GetApp().GetID() == appID
		if isUpdate && check.GetID() > selected.GetID() {
			selected = check
		}
	}
	if selected == nil {
		return Update{}, nil
	}
	return updateSnapshot(selected), nil
}

// Update is a snapshot of a trusted Pulumi check.
type Update struct {
	// StartedAt is when the stack update began.
	StartedAt time.Time
	// CompletedAt is zero until the check reports a completed update.
	CompletedAt time.Time
	// Status is the GitHub check status.
	Status string
	// Conclusion is the result of a completed update.
	Conclusion string
	// URL is the details link supplied by the Pulumi check.
	URL string
	// ID is the GitHub check run ID.
	ID int64
}

func updateSnapshot(check *github.CheckRun) Update {
	update := Update{
		ID:          check.GetID(),
		StartedAt:   check.GetStartedAt().UTC(),
		CompletedAt: check.GetCompletedAt().UTC(),
		URL:         check.GetDetailsURL(),
	}

	switch check.GetStatus() {
	case "requested", "queued", "pending", "waiting", "in_progress", "completed":
		update.Status = check.GetStatus()
	}
	if update.Status != "completed" {
		update.CompletedAt = time.Time{}
		return update
	}

	switch check.GetConclusion() {
	case "success", "failure", "cancelled", "timed_out", "action_required", "neutral", "skipped", "stale", "startup_failure":
		update.Conclusion = check.GetConclusion()
	}
	if !update.CompletedAt.IsZero() && update.CompletedAt.Before(update.StartedAt) {
		update.StartedAt = time.Time{}
		update.CompletedAt = time.Time{}
	}
	return update
}
