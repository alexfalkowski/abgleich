package threads

import (
	"iter"

	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

type position struct {
	repository string
	pull       int
}

// split returns the PRs to visit now and those to visit after the other repositories.
func (p position) split(pulls []*github.PullRequest) ([]*github.PullRequest, []*github.PullRequest) {
	if p.pull == 0 {
		return pulls, nil
	}
	i := slices.IndexFunc(pulls, func(pull *github.PullRequest) bool { return pull.GetNumber() == p.pull })
	if i < 0 {
		// The saved PR closed. Defer its siblings until the other repositories have had a turn.
		return nil, pulls
	}
	return pulls[i:], slices.Clone(pulls[:i])
}

type pullBatch struct {
	repository *github.Repository
	pulls      iter.Seq2[*github.PullRequest, error]
}

func (r *Reconciler) pullBatches(ctx context.Context, repositories []*github.Repository) iter.Seq2[pullBatch, error] {
	return func(yield func(pullBatch, error) bool) {
		var next position
		if len(repositories) != 0 {
			next = r.visitRepositories(ctx, repositories, yield)
		}
		if strings.IsEmpty(next.repository) || errors.Is(ctx.Err(), context.DeadlineExceeded) {
			r.next = next
		}
	}
}

func (r *Reconciler) visitRepositories(ctx context.Context, repositories []*github.Repository, yield func(pullBatch, error) bool) position {
	start, beginning := r.startPosition(repositories)
	next := beginning

	// Visit the starting repository's earlier PRs after the other repositories.
	var first *github.Repository
	var earlier []*github.PullRequest
	for offset := range repositories {
		index := (start + offset) % len(repositories)
		if offset > 0 {
			next = position{repository: repositories[index].GetFullName()}
		}
		if err := ctx.Err(); err != nil {
			yield(pullBatch{}, err)
			return next
		}

		repository, pulls, err := r.listRepositoryPulls(ctx, repositories[index])
		if offset == 0 {
			// A first listing that consumes the deadline yields to the next repository.
			following := repositories[(index+1)%len(repositories)]
			next = position{repository: following.GetFullName()}
			first = repository
			pulls, earlier = beginning.split(pulls)
		}

		batch := pullBatch{repository: repository, pulls: pullCandidates(ctx, repository, pulls, &next, offset == 0)}
		if !yield(batch, err) {
			return next
		}
	}

	if len(earlier) != 0 {
		next = position{repository: first.GetFullName(), pull: earlier[0].GetNumber()}
		batch := pullBatch{repository: first, pulls: pullCandidates(ctx, first, earlier, &next, false)}
		if !yield(batch, nil) {
			return next
		}
	}
	return position{}
}

func (r *Reconciler) startPosition(repositories []*github.Repository) (int, position) {
	start := slices.IndexFunc(repositories, func(repository *github.Repository) bool {
		return r.github.IsRepository(repository, r.next.repository)
	})
	if start < 0 {
		return 0, position{repository: repositories[0].GetFullName()}
	}
	return start, r.next
}

func (r *Reconciler) listRepositoryPulls(ctx context.Context, repository *github.Repository) (*github.Repository, []*github.PullRequest, error) {
	current, err := r.github.GetRepository(ctx, repository)
	if err != nil || current.GetArchived() || current.GetDisabled() {
		return repository, nil, err
	}
	pulls, err := r.github.ListOpenPullRequests(ctx, current)
	return current, pulls, err
}

func pullCandidates(ctx context.Context, repository *github.Repository, pulls []*github.PullRequest, next *position, firstBatch bool) iter.Seq2[*github.PullRequest, error] {
	return func(yield func(*github.PullRequest, error) bool) {
		for i, pull := range pulls {
			if err := ctx.Err(); err != nil {
				if i > 0 {
					*next = position{repository: repository.GetFullName(), pull: pull.GetNumber()}
				}
				yield(nil, err)
				return
			}
			if !yield(pull, nil) {
				if i > 0 || !firstBatch {
					// A PR interrupted after earlier work gets to start a fresh run.
					*next = position{repository: repository.GetFullName(), pull: pull.GetNumber()}
				} else if i+1 < len(pulls) {
					*next = position{repository: repository.GetFullName(), pull: pulls[i+1].GetNumber()}
				}
				return
			}
		}
	}
}
