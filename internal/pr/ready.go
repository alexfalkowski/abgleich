package pr

import (
	_ "embed"

	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
)

// ErrWriteAccessRequired indicates the event actor lacks repository write access.
var ErrWriteAccessRequired = errors.New("pr: the pull request author needs repository write access")

//go:embed ready.md
var reviewGuide string

func readyHandler(service github.Service) Handler {
	return func(ctx context.Context, event *github.PullRequestEvent) error {
		repo, pull, sender := event.GetRepo(), event.GetPullRequest(), event.GetSender()
		isAuthor := sender.GetType() == github.UserHuman && sender.GetID() > 0 && sender.GetID() == pull.GetUser().GetID()
		if !isAuthor || pull.GetNumber() <= 0 || !service.IsSameRepository(repo, pull) {
			return nil
		}
		if err := service.ValidateInstallation(ctx); err != nil {
			return err
		}

		allowed, err := service.HasWritePermission(ctx, repo, sender)
		if err != nil {
			return err
		}
		if !allowed {
			return ErrWriteAccessRequired
		}

		return service.AddComment(ctx, repo, pull.GetNumber(), reviewGuide)
	}
}
