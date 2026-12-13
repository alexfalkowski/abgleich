package generation

import (
	"fmt"

	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
)

// ErrorCode covers HTTP errors, failed responses, and incomplete-response reasons.
// Generation diagnostics retain only codes accepted by the local allowlist.
type ErrorCode string

// String returns the provider diagnostic code without changing its protocol value.
func (c ErrorCode) String() string {
	return string(c)
}

// IsDefined reports whether a diagnostic code is present, without validating it.
func (c ErrorCode) IsDefined() bool {
	return !strings.IsEmpty(c.String())
}

// ErrorType identifies HTTP error categories retained in generation diagnostics.
type ErrorType string

// String returns the provider's HTTP error category.
func (t ErrorType) String() string {
	return string(t)
}

// IsDefined reports whether an error category is present, without validating it.
func (t ErrorType) IsDefined() bool {
	return !strings.IsEmpty(t.String())
}

// Error exposes locally classified diagnostics for logs and advisory replies.
// Provider messages, request bodies, URLs, and credentials are never retained.
// Unrecognized provider codes/types and invalid request IDs are omitted.
type Error struct {
	// Reason describes the failure in locally written text safe for logs and replies.
	Reason string

	// Recovery gives the maintainer or operator a next step for this failure.
	Recovery string

	// Code holds a recognized provider error code or incomplete-response reason.
	// It is empty when neither is recognized or available.
	Code ErrorCode

	// Type holds a recognized category from the provider's HTTP error response.
	// It is empty when the category is unknown or unavailable.
	Type ErrorType

	// RequestID holds the validated X-Request-ID for correlation with provider logs.
	// It is empty when the header is absent or its format is unrecognized.
	RequestID string

	// StatusCode is the received HTTP status, or zero when no headers arrived.
	StatusCode int

	// RetryAfter retains the provider's requested delay, including for terminal failures.
	RetryAfter time.Duration

	// Turn identifies the provider request that failed, when known.
	Turn int

	// Retryable allows the caller to schedule one fresh conversation within its retry policy.
	Retryable bool
}

// Error includes only the safe diagnostics retained by the provider adapter.
func (f *Error) Error() string {
	return fmt.Sprintf("ai: %s (http_status=%d provider_code=%q provider_type=%q provider_request_id=%q)",
		f.Reason, f.StatusCode, f.Code, f.Type, f.RequestID)
}
