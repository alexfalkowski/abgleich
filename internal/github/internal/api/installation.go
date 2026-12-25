package api

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/ratelimit"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/body"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-sync"
	"github.com/bradleyfalzon/ghinstallation/v2"
)

func newInstallationTransport(shared *http.Client, app *ghinstallation.AppsTransport, installationID int64, limit *ratelimit.Throttle) *installationTransport {
	tokens := ghinstallation.NewFromAppsTransport(app, installationID)
	tokens.Client = shared
	return &installationTransport{
		RoundTripper: shared.Transport,
		tokens:       tokens,
		limit:        limit,
		tokenLock:    sync.NewSemaphore(1),
	}
}

type installationTransport struct {
	// RoundTripper sends requests authenticated with the installation token.
	http.RoundTripper
	tokens    *ghinstallation.Transport
	limit     *ratelimit.Throttle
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

	request := req.Clone(ratelimit.WithInstallation(ctx))
	request.Header.Set("Authorization", "token "+token)
	if strings.IsEmpty(request.Header.Get(http.AcceptKey)) {
		request.Header.Set(http.AcceptKey, "application/vnd.github.v3+json")
	}
	return t.RoundTripper.RoundTrip(request)
}

func (t *installationTransport) token(ctx context.Context) (string, error) {
	if err := t.limit.Check(ctx); err != nil {
		return strings.Empty, err
	}

	// Wait here so callers can cancel before entering ghinstallation's mutex.
	if err := t.tokenLock.Acquire(ctx, 1); err != nil {
		return strings.Empty, err
	}
	defer t.tokenLock.Release(1)

	// The throttle may have activated while we waited.
	if err := t.limit.Check(ctx); err != nil {
		return strings.Empty, err
	}
	return t.tokens.Token(ratelimit.WithTokenRenewal(ctx))
}
