package provider

import (
	"github.com/alexfalkowski/go-service/v4/config/client"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/net/url"
	"github.com/alexfalkowski/go-service/v4/os"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
	transporthttp "github.com/alexfalkowski/go-service/v4/transport/http"
	"github.com/alexfalkowski/go-service/v4/transport/http/breaker"
	"github.com/alexfalkowski/go-service/v4/transport/http/retry"
	"github.com/alexfalkowski/go-signal/v2"
)

const defaultRequestTimeout = 10 * time.Second

// NewClient returns a credential-free HTTP client and its validated base URL.
// Requests default to ten seconds and only safe methods can be retried.
func NewClient(lc signal.Lifecycle, cfg *client.Config, fs *os.FS) (*http.Client, string, error) {
	if cfg.TLS.HasKeyMaterial() || cfg.Token != nil {
		return nil, strings.Empty, errors.New("public source client requires credential-free access")
	}
	endpoint, err := url.ParseSecureURL(cfg.Endpoint)
	if err != nil {
		return nil, strings.Empty, err
	}
	parsed := endpoint.URL()
	if parsed.User != nil || parsed.ForceQuery || !strings.IsEmpty(parsed.RawQuery) || !strings.IsEmpty(parsed.Fragment) {
		return nil, strings.Empty, errors.New("endpoint must be free of credentials, queries, and fragments")
	}

	timeout := cfg.Timeout
	if timeout == 0 {
		timeout = defaultRequestTimeout
	}

	connection, err := transporthttp.NewClient(
		transporthttp.WithClientLifecycle(lc),
		transporthttp.WithClientFS(fs),
		transporthttp.WithClientTLS(cfg.TLS),
		transporthttp.WithClientTimeout(timeout),
		transporthttp.WithClientBreaker(breaker.NewConfig(cfg.Breaker)),
		transporthttp.WithClientRetry(retry.NewConfig(cfg.Retry), retry.SafeMethods),
	)
	if err != nil {
		return nil, strings.Empty, err
	}
	return connection, strings.TrimRight(endpoint.String(), "/"), nil
}
