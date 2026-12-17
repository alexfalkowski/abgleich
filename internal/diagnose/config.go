package diagnose

import (
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/telemetry"
	"github.com/alexfalkowski/abgleich/internal/diagnose/release"
)

// Config enables the release diagnostic when its settings are present.
type Config struct {
	// Release selects the repository, stack, and evidence sources.
	Release *release.Config `yaml:"release,omitempty" json:"release,omitempty" toml:"release,omitempty" validate:"omitempty"`
}

func releaseConfig(config *Config) *release.Config {
	if config == nil {
		return nil
	}
	return config.Release
}

func telemetryConfig(config *release.Config) *telemetry.Config {
	if config == nil {
		return nil
	}
	return config.Telemetry
}
