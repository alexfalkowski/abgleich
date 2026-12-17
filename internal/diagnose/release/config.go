package release

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/telemetry"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v3/time"
)

const (
	defaultInterval = 30 * time.Second
	defaultTimeout  = 2 * time.Minute
)

// Config opts the repository and stack into release diagnosis and selects its
// provider, job timing, and optional access to version-matched runtime evidence.
type Config struct {
	// Telemetry enables read-only Einblick lookups when present.
	Telemetry *telemetry.Config `yaml:"telemetry,omitempty" json:"telemetry,omitempty" toml:"telemetry,omitempty" validate:"omitempty"`

	// Repository is the Infraops repository's full name.
	Repository string `yaml:"repository" json:"repository" toml:"repository" validate:"required"`

	// Stack is the exact application stack to diagnose.
	Stack string `yaml:"stack" json:"stack" toml:"stack" validate:"required"`

	// ModelConfig selects the provider, model, and optional effort.
	ai.ModelConfig `yaml:",inline" json:",inline" toml:",inline"`

	// Config selects an independent job interval and timeout.
	scheduler.Config `yaml:",inline" json:",inline" toml:",inline"`
}

// GetInterval returns the job interval, defaulting to thirty seconds.
func (c *Config) GetInterval() time.Duration {
	if c.Interval == 0 {
		return defaultInterval
	}
	return c.Interval
}

// GetTimeout returns the complete job's timeout, defaulting to two minutes.
func (c *Config) GetTimeout() time.Duration {
	if c.Timeout == 0 {
		return defaultTimeout
	}
	return c.Timeout
}
