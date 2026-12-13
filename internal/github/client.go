package github

import (
	"github.com/alexfalkowski/go-service/v3/env"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/id"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-signal/v2"
	"github.com/alexfalkowski/go-sync"
	"github.com/bradleyfalzon/ghinstallation/v2"
	"github.com/google/go-github/v93/github"
)

// ClientParams supplies startup credentials and the GitHub transport settings.
type ClientParams struct {
	// In marks the injected dependencies.
	signal.In

	// Lifecycle closes the shared pool during shutdown.
	Lifecycle signal.Lifecycle

	// ID generates outbound request identifiers.
	ID id.Generator

	// Config supplies the endpoint and App identity.
	Config *Config

	// FS resolves the configured App private key and client TLS sources at startup.
	FS *os.FS

	// Logger records outbound HTTP outcomes.
	Logger *logger.Logger

	// UserAgent identifies the worker in outbound API requests.
	UserAgent env.UserAgent
}

// NewClient reads the App key at startup and prepares App and installation clients.
// The key must be valid RSA PEM. Replacing it requires a restart.
func NewClient(params ClientParams) (*Client, error) {
	app := params.Config.App
	key, err := params.FS.ReadSource(app.PrivateKey)
	if err != nil {
		return nil, errors.Prefix("github: app private key", err)
	}

	limit, err := newThrottle(params)
	if err != nil {
		return nil, errors.Prefix("github.client", err)
	}
	httpClient, endpoint, err := newHTTPClient(params, limit)
	if err != nil {
		return nil, errors.Prefix("github.client", err)
	}

	appAuth, err := ghinstallation.NewAppsTransport(httpClient.Transport, app.ID, key)
	if err != nil {
		return nil, err
	}
	appAuth.BaseURL = endpoint

	application, err := newAPIClient(httpClient, appAuth, endpoint)
	if err != nil {
		return nil, err
	}

	tokens := ghinstallation.NewFromAppsTransport(appAuth, app.InstallationID)
	tokens.Client = httpClient
	auth := &installationTransport{
		RoundTripper: httpClient.Transport,
		tokens:       tokens,
		limit:        limit,
		tokenLock:    sync.NewSemaphore(1),
	}
	installation, err := newAPIClient(httpClient, auth, endpoint)
	if err != nil {
		return nil, err
	}

	return &Client{installation: installation, application: application, limit: limit}, nil
}

// Client supplies installation access. The application client uses JWTs to
// validate installation ownership.
type Client struct {
	installation *github.Client
	application  *github.Client
	limit        *throttle
}

func newAPIClient(shared *http.Client, auth http.RoundTripper, endpoint string) (*github.Client, error) {
	client := *shared
	client.Transport = auth
	return github.NewClient(github.WithHTTPClient(&client), github.WithURLs(&endpoint, &endpoint))
}
