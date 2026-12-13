package ai

import "github.com/alexfalkowski/abgleich/internal/ai/internal/generation"

// GenerationError exposes [generation.Error] to AI features.
type GenerationError = generation.Error

// ProviderErrorCode exposes [generation.ErrorCode] to AI features.
type ProviderErrorCode = generation.ErrorCode

// ProviderErrorType exposes [generation.ErrorType] to AI features.
type ProviderErrorType = generation.ErrorType
