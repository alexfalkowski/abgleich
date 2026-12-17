package release

import (
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/circleci"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/pulumi"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
)

const deploymentJob = "apps_update"

func (c *Command) deployment(ctx context.Context, repo *github.Repository, sha string) (deployment, error) {
	update, updateErr := c.pulumi.FindUpdate(ctx, repo, sha, c.config.Stack)
	if err := ctx.Err(); err != nil {
		return deployment{}, err
	}

	job, jobErr := c.circleci.FindJob(ctx, repo, sha, deploymentJob)
	if err := ctx.Err(); err != nil {
		return deployment{}, err
	}

	return deployment{
		Update: result[pulumi.Update]{Value: update, Err: updateErr},
		Job:    result[circleci.Job]{Value: job, Err: jobErr},
	}, nil
}

type deployment struct {
	// Update holds the Pulumi stack lookup for the merge commit.
	Update result[pulumi.Update]
	// Job holds the CircleCI deployment job lookup for the same commit.
	Job result[circleci.Job]
}

type result[T any] struct {
	// Err holds the error when the lookup fails.
	Err error
	// Value holds the lookup result. A successful lookup with no match returns the zero value.
	Value T
}
