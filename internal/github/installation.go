package github

import (
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/body"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-sync"
	"github.com/bradleyfalzon/ghinstallation/v2"
)

// ValidateInstallation rejects an installation for another App or account and
// suspended installations. Each sweep, event check, and comment command checks fresh state.
func (s *service) ValidateInstallation(ctx context.Context) error {
	installation, _, err := s.client.application.Apps.GetInstallation(ctx, s.config.App.InstallationID)
	if err != nil {
		return errors.Prefix("github: installation", err)
	}

	sameInstallation := installation.GetID() == s.config.App.InstallationID
	sameApp := installation.GetAppID() == s.config.App.ID
	sameOwner := strings.ToLower(installation.GetAccount().GetLogin()) == strings.ToLower(s.config.Owner)
	suspended := installation != nil && installation.SuspendedAt != nil

	if !sameInstallation || !sameApp || !sameOwner || suspended {
		return errors.New("github: installation does not match the configured app and owner or is suspended")
	}

	return nil
}

type installationTransport struct {
	http.RoundTripper
	tokens    *ghinstallation.Transport
	limit     *throttle
	tokenLock *sync.Semaphore
}

// RoundTrip authenticates the request with an installation token.
func (t *installationTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	ctx := req.Context()
	token, err := t.token(ctx)
	if err != nil {
		body.Close(req.Body)
		return nil, err
	}

	// The throttle applies to installation API calls. Mark them after token renewal.
	request := req.Clone(context.WithValue(ctx, installationRequest, true))
	request.Header.Set("Authorization", "token "+token)
	if strings.IsEmpty(request.Header.Get(http.AcceptKey)) {
		request.Header.Set(http.AcceptKey, "application/vnd.github.v3+json")
	}
	return t.RoundTripper.RoundTrip(request)
}

func (t *installationTransport) token(ctx context.Context) (string, error) {
	if err := t.limit.check(ctx, nil); err != nil {
		return strings.Empty, err
	}

	// Wait here so callers can cancel before entering ghinstallation's mutex.
	if err := t.tokenLock.Acquire(ctx, 1); err != nil {
		return strings.Empty, err
	}
	defer t.tokenLock.Release(1)

	// The throttle may have activated while we waited.
	if err := t.limit.check(ctx, nil); err != nil {
		return strings.Empty, err
	}
	return t.tokens.Token(ctx)
}
