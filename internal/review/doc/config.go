package doc

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/time"
)

const (
	defaultInterval = 30 * time.Second
	defaultTimeout  = 4 * time.Minute
)

// Config selects the documentation review model and independent job schedule.
// Omit the block to disable documentation reviews. Zero durations use 30s and 4m.
type Config struct {
	// ModelConfig selects the documentation review provider, model, and optional effort.
	ai.ModelConfig `yaml:",inline" json:",inline" toml:",inline"`

	// Config controls scheduled runs and the deadline for a complete job.
	scheduler.Config `yaml:",inline" json:",inline" toml:",inline"`
}

// IsEnabled reports whether documentation review configuration is present.
func (c *Config) IsEnabled() bool {
	return c != nil
}

// GetInterval returns the documentation review interval, defaulting to thirty seconds when zero.
// Config must be non-nil.
func (c *Config) GetInterval() time.Duration {
	if c.Interval == 0 {
		return defaultInterval
	}

	return c.Interval
}

// GetTimeout returns the job deadline, defaulting to four minutes when zero.
// Config must be non-nil.
func (c *Config) GetTimeout() time.Duration {
	if c.Timeout == 0 {
		return defaultTimeout
	}

	return c.Timeout
}
