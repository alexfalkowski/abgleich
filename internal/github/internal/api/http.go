package api

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/ratelimit"
	"github.com/alexfalkowski/go-service/v4/config/client"
	"github.com/alexfalkowski/go-service/v4/crypto/tls"
	"github.com/alexfalkowski/go-service/v4/meta"
	"github.com/alexfalkowski/go-service/v4/net/http"
	transporthttp "github.com/alexfalkowski/go-service/v4/transport/http"
	"github.com/alexfalkowski/go-service/v4/transport/http/breaker"
	"github.com/alexfalkowski/go-service/v4/transport/http/retry"
)

func newHTTPClient(params ClientParams) (*http.Client, *ratelimit.Throttle, error) {
	cfg := params.Config
	var tlsConfig *tls.Config
	if cfg.TLS.IsEnabled() {
		var err error
		tlsConfig, err = client.NewConfig(params.FS, cfg.TLS)
		if err != nil {
			return nil, nil, err
		}
	}

	// Retries run through the throttle. The throttle wraps the shared breaker.
	pool := http.NewTransport(tlsConfig)
	var upstream http.RoundTripper = pool
	if breakerConfig := breaker.NewConfig(cfg.Breaker); breakerConfig != nil {
		upstream = breaker.NewRoundTripper(pool, breakerConfig.Options()...)
	}
	limit := ratelimit.NewThrottle(pool, upstream, params.Logger)
	client, err := transporthttp.NewClient(
		transporthttp.WithClientLifecycle(params.Lifecycle),
		transporthttp.WithClientRoundTripper(limit),
		transporthttp.WithClientTimeout(params.Timeout),
		transporthttp.WithClientRetry(retry.NewConfig(cfg.Retry), retry.SafeMethods),
		transporthttp.WithClientLogger(params.Logger),
		transporthttp.WithClientUserAgent(params.UserAgent),
		transporthttp.WithClientID(params.ID),
	)
	if err != nil {
		return nil, nil, err
	}

	client.Transport = &userAgentTransport{RoundTripper: client.Transport}

	return client, limit, nil
}

type userAgentTransport struct {
	// RoundTripper sends requests after the webhook's user agent has been cleared.
	http.RoundTripper
}

// RoundTrip clears inbound user-agent metadata because GitHub rejects Hookshot API requests.
func (t *userAgentTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	ctx := meta.WithAttributes(req.Context(), meta.WithUserAgent(meta.Blank()))
	return t.RoundTripper.RoundTrip(req.Clone(ctx))
}
