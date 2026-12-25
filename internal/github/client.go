package github

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v4/env"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/id"
	"github.com/alexfalkowski/go-service/v4/os"
	"github.com/alexfalkowski/go-service/v4/telemetry/logger"
	"github.com/alexfalkowski/go-signal/v2"
)

type apiParams struct {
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

func newAPI(params apiParams) (*api.Client, error) {
	app := params.Config.App
	key, err := params.FS.ReadSource(app.PrivateKey)
	if err != nil {
		return nil, errors.Prefix("github: app private key", err)
	}

	return api.NewClient(api.ClientParams{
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
}
