package github

import (
	"github.com/alexfalkowski/go-service/v3/config/client"
	"github.com/alexfalkowski/go-service/v3/crypto/tls"
	"github.com/alexfalkowski/go-service/v3/meta"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/strings"
	transporthttp "github.com/alexfalkowski/go-service/v3/transport/http"
	"github.com/alexfalkowski/go-service/v3/transport/http/breaker"
	"github.com/alexfalkowski/go-service/v3/transport/http/retry"
)

func newHTTPClient(params ClientParams, limit *throttle) (*http.Client, string, error) {
	cfg := params.Config
	// Retries run through the throttle. The throttle wraps the shared breaker.
	httpClient, endpoint, err := transporthttp.NewClientFromConfig(cfg.Client,
		transporthttp.WithClientLifecycle(params.Lifecycle),
		transporthttp.WithClientRoundTripper(limit),
		transporthttp.WithClientBreaker(nil),
		transporthttp.WithClientTimeout(cfg.GetTimeout()),
		transporthttp.WithClientRetry(retry.NewConfig(cfg.Client.Retry), retry.SafeMethods),
		transporthttp.WithClientLogger(params.Logger),
		transporthttp.WithClientUserAgent(params.UserAgent),
		transporthttp.WithClientID(params.ID),
	)
	if err != nil {
		return nil, strings.Empty, err
	}

	httpClient.CheckRedirect = http.SameOriginRedirect
	httpClient.Transport = &userAgentTransport{RoundTripper: httpClient.Transport}

	return httpClient, endpoint.String(), nil
}

func newThrottle(params ClientParams) (*throttle, error) {
	cfg := params.Config.Client

	var tlsConfig *tls.Config
	if cfg.TLS.IsEnabled() {
		var err error
		tlsConfig, err = client.NewConfig(params.FS, cfg.TLS)
		if err != nil {
			return nil, err
		}
	}

	pool := http.NewTransport(tlsConfig)

	var upstream http.RoundTripper
	if breakerConfig := breaker.NewConfig(cfg.Breaker); breakerConfig != nil {
		upstream = breaker.NewRoundTripper(pool, breakerConfig.Options()...)
	} else {
		upstream = pool
	}

	return &throttle{Transport: pool, upstream: upstream, logger: params.Logger}, nil
}

type userAgentTransport struct {
	http.RoundTripper
}

// RoundTrip clears inbound user-agent metadata because GitHub rejects Hookshot API requests.
func (t *userAgentTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	ctx := meta.WithAttributes(req.Context(), meta.WithUserAgent(meta.Blank()))
	return t.RoundTripper.RoundTrip(req.Clone(ctx))
}
