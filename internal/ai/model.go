package ai

import "github.com/alexfalkowski/abgleich/internal/ai/internal/generation"

// ModelConfig selects a named provider connection, model, and optional effort.
type ModelConfig struct {
	// Provider names a connection under ai.providers.
	Provider string `yaml:"provider,omitempty" json:"provider,omitempty" toml:"provider,omitempty" validate:"required"`

	// Model selects the required provider model for generation.
	Model string `yaml:"model,omitempty" json:"model,omitempty" toml:"model,omitempty" validate:"required"`

	// Effort optionally selects model-supported effort; empty leaves its default.
	Effort Effort `yaml:"effort,omitempty" json:"effort,omitempty" toml:"effort,omitempty" validate:"omitempty,oneof=none minimal low medium high xhigh max"`
}

// Effort exposes [generation.Effort] to AI features.
type Effort = generation.Effort

// EffortNone requests no reasoning when supported by the model.
const EffortNone Effort = "none"

// EffortMinimal requests minimal reasoning when supported by the model.
const EffortMinimal Effort = "minimal"

// EffortLow requests low effort when supported by the model.
const EffortLow Effort = "low"

// EffortMedium requests medium effort when supported by the model.
const EffortMedium Effort = "medium"

// EffortHigh requests high effort when supported by the model.
const EffortHigh Effort = "high"

// EffortExtraHigh requests extra-high effort when supported by the model.
const EffortExtraHigh Effort = "xhigh"

// EffortMax requests maximum effort when supported by the model.
const EffortMax Effort = "max"
