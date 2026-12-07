package github

import (
	"iter"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-sync"
)

// RepositoryCursor remembers where one scheduled sweep should begin after a
// deadline. Its zero value starts at the front of the discovery result.
type RepositoryCursor struct {
	next  string
	mutex sync.Mutex
}

// Repositories visits a fresh discovery result from the remembered repository,
// wrapping once. A missing repository falls back to discovery order. It yields
// the cancellation cause if the context ends before a repository is attempted.
// A repository interrupted after earlier work gets a full turn next time. If
// the first repository consumes the deadline, its successor gets that turn.
func (c *RepositoryCursor) Repositories(ctx context.Context, repositories []*Repository) iter.Seq2[*Repository, error] {
	return func(yield func(*Repository, error) bool) {
		start := c.start(repositories)
		for offset := range repositories {
			index := (start + offset) % len(repositories)
			if cause := context.Cause(ctx); cause != nil {
				c.interrupted(ctx, repositories[index])
				yield(nil, cause)
				return
			}

			if !yield(repositories[index], nil) {
				if offset == 0 {
					index = (index + 1) % len(repositories)
				}
				c.interrupted(ctx, repositories[index])
				return
			}
		}
		c.remember(strings.Empty)
	}
}

func (c *RepositoryCursor) start(repositories []*Repository) int {
	c.mutex.Lock()
	next := c.next
	c.mutex.Unlock()

	if strings.IsEmpty(next) {
		return 0
	}

	return max(0, slices.IndexFunc(repositories, func(repository *Repository) bool {
		return strings.ToLower(repository.GetFullName()) == next
	}))
}

func (c *RepositoryCursor) interrupted(ctx context.Context, repository *Repository) {
	if errors.Is(ctx.Err(), context.DeadlineExceeded) {
		c.remember(strings.ToLower(repository.GetFullName()))
	}
}

func (c *RepositoryCursor) remember(next string) {
	c.mutex.Lock()
	defer c.mutex.Unlock()
	c.next = next
}
