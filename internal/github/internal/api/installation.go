package api

import (
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/body"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-sync"
	"github.com/bradleyfalzon/ghinstallation/v2"
)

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
