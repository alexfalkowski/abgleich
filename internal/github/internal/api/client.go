package api

import (
	"github.com/alexfalkowski/go-service/v3/config/client"
	"github.com/alexfalkowski/go-service/v3/env"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/id"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/alexfalkowski/go-signal/v2"
	"github.com/alexfalkowski/go-sync"
	"github.com/bradleyfalzon/ghinstallation/v2"
	"github.com/google/go-github/v93/github"
)

// PageSize is the page size used for GitHub REST listings.
const PageSize = 100

// ClientParams supplies App identity and outbound transport settings.
type ClientParams struct {
	// Lifecycle closes the shared pool during shutdown.
	Lifecycle signal.Lifecycle

	// ID generates outbound request identifiers.
	ID id.Generator

	// Config supplies the endpoint, TLS, retry, and breaker settings.
	Config *client.Config

	// FS resolves client TLS sources at startup.
	FS *os.FS

	// Logger records outbound HTTP outcomes.
	Logger *logger.Logger

	// UserAgent identifies the worker in outbound API requests.
	UserAgent env.UserAgent

	// Key is the App's RSA private key in PEM format.
	Key []byte

	// Timeout is the HTTP request budget, including retries.
	Timeout time.Duration

	// AppID identifies the GitHub App issuing the JWT.
	AppID int64

	// InstallationID identifies the installation whose tokens the client uses.
	InstallationID int64
}

// NewClient constructs the App and installation clients around a shared HTTP pool.
func NewClient(params ClientParams) (*Client, error) {
	limit, err := newThrottle(params)
	if err != nil {
		return nil, errors.Prefix("github.client", err)
	}
	httpClient, endpoint, err := newHTTPClient(params, limit)
	if err != nil {
		return nil, errors.Prefix("github.client", err)
	}

	appAuth, err := ghinstallation.NewAppsTransport(httpClient.Transport, params.AppID, params.Key)
	if err != nil {
		return nil, err
	}
	appAuth.BaseURL = endpoint

	application, err := newAPIClient(httpClient, appAuth, endpoint)
	if err != nil {
		return nil, err
	}

	tokens := ghinstallation.NewFromAppsTransport(appAuth, params.InstallationID)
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

// Installation returns the SDK client authenticated as the configured installation.
func (c *Client) Installation() *github.Client {
	return c.installation
}

// Application returns the SDK client authenticated with the App JWT.
func (c *Client) Application() *github.Client {
	return c.application
}

func newAPIClient(shared *http.Client, auth http.RoundTripper, endpoint string) (*github.Client, error) {
	client := *shared
	client.Transport = auth
	return github.NewClient(github.WithHTTPClient(&client), github.WithURLs(&endpoint, &endpoint))
}
