package review

import (
	"github.com/alexfalkowski/abgleich/internal/review/code"
	"github.com/alexfalkowski/abgleich/internal/review/doc"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/abgleich/internal/review/security"
	"github.com/alexfalkowski/abgleich/internal/review/test"
)

// Config composes independent review settings with shared source access.
// An omitted feature disables only that review command and job.
type Config struct {
	// Code enables code reviews and their independent model and schedule when present.
	Code *code.Config `yaml:"code,omitempty" json:"code,omitempty" toml:"code,omitempty" validate:"omitempty"`

	// Security enables security reviews and their independent model and schedule when present.
	Security *security.Config `yaml:"security,omitempty" json:"security,omitempty" toml:"security,omitempty" validate:"omitempty"`

	// Test enables test reviews and their independent model and schedule when present.
	Test *test.Config `yaml:"test,omitempty" json:"test,omitempty" toml:"test,omitempty" validate:"omitempty"`

	// Doc enables documentation reviews with their own model and schedule.
	Doc *doc.Config `yaml:"doc,omitempty" json:"doc,omitempty" toml:"doc,omitempty" validate:"omitempty"`

	// Config shares trusted source endpoint settings between review features.
	provider.Config `yaml:",inline" json:",inline" toml:",inline"`
}

// IsEnabled reports whether review configuration is present. Each feature's
// configuration independently enables its command and job.
func (c *Config) IsEnabled() bool {
	return c != nil
}

func codeConfig(cfg *Config) *code.Config {
	if !cfg.IsEnabled() {
		return nil
	}

	return cfg.Code
}

func securityConfig(cfg *Config) *security.Config {
	if !cfg.IsEnabled() {
		return nil
	}

	return cfg.Security
}

func testConfig(cfg *Config) *test.Config {
	if !cfg.IsEnabled() {
		return nil
	}

	return cfg.Test
}

func docConfig(cfg *Config) *doc.Config {
	if !cfg.IsEnabled() {
		return nil
	}

	return cfg.Doc
}

func sourceConfig(cfg *Config) *provider.Config {
	if !cfg.IsEnabled() {
		return nil
	}

	return &cfg.Config
}
