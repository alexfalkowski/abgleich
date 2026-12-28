package github

import (
	"strconv"

	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/encoding/codec"
	"github.com/alexfalkowski/go-service/v4/encoding/json"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/net/http/body"
	"github.com/alexfalkowski/go-service/v4/net/url"
	"github.com/alexfalkowski/go-service/v4/strings"
)

// GetIssue reads one issue without following transfers to other repositories.
func (s *service) GetIssue(ctx context.Context, repo *Repository, number int) (*Issue, error) {
	ctx, cancel := context.WithTimeout(ctx, s.config.GetTimeout())
	defer cancel()

	client := s.client.Installation()
	repository := strings.Concat("repos/", url.PathEscape(repo.GetOwner().GetLogin()), "/", url.PathEscape(repo.GetName()))
	path := strings.Concat(repository, "/issues/", strconv.Itoa(number))
	request, err := client.NewRequest(ctx, http.MethodGet, path, nil)
	if err != nil {
		return nil, err
	}

	response, err := client.Client().Transport.RoundTrip(request)
	if err != nil {
		return nil, err
	}
	defer body.Close(response.Body)

	if response.StatusCode != http.StatusOK {
		return nil, errors.New("github: issue unavailable")
	}

	var issue Issue
	if err := json.NewEncoder().Decode(response.Body, &issue, codec.WithDiscardUnknown()); err != nil {
		return nil, err
	}

	if err := s.validateIssue(repo, number, &issue); err != nil {
		return nil, err
	}

	return &issue, nil
}

func (s *service) validateIssue(repo *Repository, number int, issue *Issue) error {
	repositoryURL := strings.Concat(s.client.Installation().BaseURL(), "repos/", repo.GetFullName())
	issueURL := strings.Concat(repositoryURL, "/issues/", strconv.Itoa(number))

	hasRequiredFields := issue.GetID() > 0 && !strings.IsEmpty(issue.GetTitle())
	sameRepository := strings.ToLower(issue.GetRepositoryURL()) == strings.ToLower(repositoryURL)
	sameIssue := issue.GetNumber() == number && strings.ToLower(issue.GetURL()) == strings.ToLower(issueURL)

	if issue.IsPullRequest() || !hasRequiredFields || !sameRepository || !sameIssue {
		return errors.New("github: invalid issue identity")
	}

	return nil
}
