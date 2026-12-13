package github

import (
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/google/go-github/v93/github"
)

// Reaction selects GitHub reaction content.
type Reaction string

// ReactionEyes acknowledges receipt of a command.
const ReactionEyes Reaction = "eyes"

// ReactionThumbsUp acknowledges an accepted command.
const ReactionThumbsUp Reaction = "+1"

// ReactionThumbsDown marks an inline finding for dismissal.
const ReactionThumbsDown Reaction = "-1"

// ReactionConfused reports a declined command.
const ReactionConfused Reaction = "confused"

// String returns the reaction content accepted by GitHub.
func (r Reaction) String() string {
	return string(r)
}

// AddCommentReaction validates the returned reaction after the command has
// validated installation ownership.
func (s *service) AddCommentReaction(ctx context.Context, repo *Repository, comment *IssueComment, content Reaction) error {
	reaction, _, err := s.client.Installation().Reactions.CreateIssueCommentReaction(ctx, repo.GetOwner().GetLogin(), repo.GetName(), comment.GetID(), content.String())
	if err != nil {
		return err
	}

	if reaction.GetID() <= 0 || reaction.GetContent() != content.String() {
		return errors.New("github: comment reaction returned an incomplete or mismatched response")
	}

	return nil
}

// HasAuthorizedThumbsDown checks the exact review comment for a thumbs-down
// from a human with current write access to the repository.
func (s *service) HasAuthorizedThumbsDown(ctx context.Context, repo *Repository, comment *PullRequestComment) (bool, error) {
	if summary := comment.GetReactions(); summary != nil && summary.GetMinusOne() == 0 {
		return false, nil
	}

	opts := &github.ListReactionOptions{Content: ReactionThumbsDown.String()}
	opts.PerPage = pageSize
	for {
		page, response, err := s.client.Installation().Reactions.ListPullRequestCommentReactions(
			ctx, repo.GetOwner().GetLogin(), repo.GetName(), comment.GetID(), opts,
		)
		if err != nil {
			return false, err
		}
		if page == nil {
			return false, errors.New("github: review reactions returned a missing page")
		}
		allowed, err := s.authorizedThumbsDown(ctx, repo, page)
		if allowed || err != nil {
			return allowed, err
		}
		if response.NextPage == 0 {
			return false, nil
		}
		if response.NextPage <= opts.Page {
			return false, errors.New("github: review reactions have invalid pagination")
		}
		opts.Page = response.NextPage
	}
}

func (s *service) authorizedThumbsDown(ctx context.Context, repo *Repository, reactions []*github.Reaction) (bool, error) {
	for _, reaction := range reactions {
		if reaction.GetID() <= 0 || reaction.GetContent() != ReactionThumbsDown.String() {
			return false, errors.New("github: review reaction returned an incomplete or mismatched response")
		}
		allowed, err := s.canDismissFinding(ctx, repo, reaction.GetUser())
		if allowed || err != nil {
			return allowed, err
		}
	}
	return false, nil
}

func (s *service) canDismissFinding(ctx context.Context, repo *Repository, user *User) (bool, error) {
	if user.GetType() != UserHuman || user.GetID() <= 0 || strings.IsEmpty(user.GetLogin()) {
		return false, nil
	}
	allowed, err := s.HasWritePermission(ctx, repo, user)
	if response, ok := errors.AsType[*github.ErrorResponse](err); ok && response.Response != nil && response.Response.StatusCode == http.StatusNotFound {
		return false, nil
	}
	return allowed, err
}
