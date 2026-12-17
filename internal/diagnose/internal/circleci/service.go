package circleci

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
)

const publisherID = 676531

// NewService uses the GitHub service to access CircleCI commit statuses.
func NewService(service github.Service) *Service {
	return &Service{github: service}
}

// Service reads CircleCI job statuses through GitHub.
type Service struct {
	github github.Service
}

// FindJob returns the job when GitHub identifies CircleCI as the creator of the
// latest status for name at sha. Otherwise it returns a zero Job.
func (s *Service) FindJob(ctx context.Context, repo *github.Repository, sha, name string) (Job, error) {
	status, err := s.github.FindCommitStatus(ctx, repo, sha, strings.Concat("ci/circleci: ", name))
	if err != nil || status == nil {
		return Job{}, err
	}

	if status.GetCreator().GetID() != publisherID {
		return Job{}, nil
	}

	switch status.GetState() {
	case github.StatusSuccess, github.StatusFailure, github.StatusError, github.StatusPending:
		return Job{
			ID:        status.GetID(),
			State:     status.GetState(),
			UpdatedAt: status.GetUpdatedAt().UTC(),
			URL:       status.GetTargetURL(),
		}, nil
	default:
		return Job{}, nil
	}
}

// Job is a snapshot of a CircleCI commit status.
type Job struct {
	// UpdatedAt is the timestamp of the GitHub status.
	UpdatedAt time.Time
	// State is the state reported by GitHub.
	State string
	// URL is the target link supplied by CircleCI when available.
	URL string
	// ID is the GitHub commit status ID.
	ID int64
}

// Failed reports whether GitHub reports the job as failed or errored.
func (j Job) Failed() bool {
	return j.State == github.StatusError || j.State == github.StatusFailure
}
