package telemetry

import "github.com/alexfalkowski/go-service/v4/config/client"

// Config opts in to reading Einblick. Omission disables telemetry.
type Config struct {
	// Client defines the Einblick base endpoint and HTTP settings.
	Client *client.Config `yaml:"client,omitempty" json:"client,omitempty" toml:"client,omitempty" validate:"required"`
}
