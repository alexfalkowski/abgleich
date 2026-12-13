package github

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v3/env"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/id"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-signal/v2"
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

	client, err := api.NewClient(api.ClientParams{
		Lifecycle:      params.Lifecycle,
		ID:             params.ID,
		Config:         params.Config.Client,
		FS:             params.FS,
		Logger:         params.Logger,
		UserAgent:      params.UserAgent,
		Key:            key,
		Timeout:        params.Config.GetTimeout(),
		AppID:          app.ID,
		InstallationID: app.InstallationID,
	})
	if err != nil {
		return nil, err
	}

	return &Client{api: client}, nil
}

// Client holds the shared authenticated GitHub API clients for service wiring.
type Client struct {
	api *api.Client
}
