package api

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/ratelimit"
	"github.com/alexfalkowski/go-service/v4/config/client"
	"github.com/alexfalkowski/go-service/v4/env"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/id"
	"github.com/alexfalkowski/go-service/v4/os"
	"github.com/alexfalkowski/go-service/v4/telemetry/logger"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/alexfalkowski/go-signal/v2"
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
	shared, limit, err := newHTTPClient(params)
	if err != nil {
		return nil, errors.Prefix("github.client", err)
	}

	application, appAuth, err := newApplication(shared, params)
	if err != nil {
		return nil, err
	}

	auth := newInstallationTransport(shared, appAuth, params.InstallationID, limit)
	installation, err := application.Clone(github.WithTransport(auth))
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
	limit        *ratelimit.Throttle
}

// Installation returns the SDK client authenticated as the configured installation.
func (c *Client) Installation() *github.Client {
	return c.installation
}

// Application returns the SDK client authenticated with the App JWT.
func (c *Client) Application() *github.Client {
	return c.application
}
