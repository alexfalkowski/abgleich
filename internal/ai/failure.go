package ai

import (
	"fmt"
	"io"
	"math"
	"net"
	"regexp"
	"strconv"
	"syscall"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/responses"
)

func knownProviderCode(code string) ProviderErrorCode {
	// These are protocol identifiers, never arbitrary provider text echoed from input.
	providerCode := ProviderErrorCode(code)
	switch providerCode {
	case codeContextLimit, codeInvalidReasoning, codeInvalidKey,
		codeModelNotFound, codeRateLimit, codeInsufficientQuota,
		codeBillingLimit, codeServerError, codeServerOverloaded,
		codeSlowDown, codeOrgSpendLimit, codeProjectSpendLimit,
		codeOrgUsageLimit, codeInvalidPrompt, codeContentFilter,
		codeMaxOutputTokens, codeMaxMessages:
		return providerCode
	default:
		return strings.Empty
	}
}

// ProviderErrorCode covers HTTP errors, failed responses, and incomplete-response reasons.
// Generation diagnostics retain only codes accepted by the local allowlist.
type ProviderErrorCode string

const (
	codeContextLimit      ProviderErrorCode = "context_length_exceeded"
	codeInvalidReasoning  ProviderErrorCode = "invalid_encrypted_content"
	codeInvalidKey        ProviderErrorCode = "invalid_api_key"
	codeModelNotFound     ProviderErrorCode = "model_not_found"
	codeRateLimit         ProviderErrorCode = ProviderErrorCode(responses.ResponseErrorCodeRateLimitExceeded)
	codeInsufficientQuota ProviderErrorCode = "insufficient_quota"
	codeBillingLimit      ProviderErrorCode = "billing_hard_limit_reached"
	codeServerError       ProviderErrorCode = ProviderErrorCode(responses.ResponseErrorCodeServerError)
	codeServerOverloaded  ProviderErrorCode = "server_is_overloaded"
	codeSlowDown          ProviderErrorCode = "slow_down"
	codeOrgSpendLimit     ProviderErrorCode = "organization_spend_limit_exceeded"
	codeProjectSpendLimit ProviderErrorCode = "project_spend_limit_exceeded"
	codeOrgUsageLimit     ProviderErrorCode = "organization_usage_limit_exceeded"
	codeInvalidPrompt     ProviderErrorCode = ProviderErrorCode(responses.ResponseErrorCodeInvalidPrompt)
	codeContentFilter     ProviderErrorCode = "content_filter"
	codeMaxOutputTokens   ProviderErrorCode = "max_output_tokens"
	codeMaxMessages       ProviderErrorCode = "max_messages"
)

// String returns the provider diagnostic code without changing its protocol value.
func (c ProviderErrorCode) String() string {
	return string(c)
}

// IsDefined reports whether a diagnostic code is present, without validating it.
func (c ProviderErrorCode) IsDefined() bool {
	return !strings.IsEmpty(c.String())
}

const (
	typeInvalidRequest    ProviderErrorType = "invalid_request_error"
	typeAuthentication    ProviderErrorType = "authentication_error"
	typePermission        ProviderErrorType = "permission_error"
	typeRateLimit         ProviderErrorType = "rate_limit_error"
	typeServer            ProviderErrorType = "server_error"
	typeInsufficientQuota ProviderErrorType = "insufficient_quota"
)

// ProviderErrorType identifies HTTP error categories retained in generation diagnostics.
type ProviderErrorType string

// String returns the provider's HTTP error category.
func (t ProviderErrorType) String() string {
	return string(t)
}

// IsDefined reports whether an error category is present, without validating it.
func (t ProviderErrorType) IsDefined() bool {
	return !strings.IsEmpty(t.String())
}

var (
	providerRequestID    = regexp.MustCompile(`^req_[a-fA-F0-9]{32}$`)
	errInferenceDeadline = errors.New("ai: inference deadline exceeded")
)

func requestFailure(ctx context.Context, err error, response *http.Response) *GenerationError {
	failure := &GenerationError{
		Reason:   "The AI request failed before a complete response was received.",
		Recovery: "Inspect the worker's AI generation diagnostics for the failed request.",
	}

	switch {
	case errors.Is(err, errInferenceDeadline):
		failure.Reason = "The AI conversation exceeded its deadline."
		failure.Recovery = "Check the inference and job budgets, including time spent on source lookups."
	// An HTTP timeout can also match DeadlineExceeded while the job still has time.
	case errors.Is(ctx.Err(), context.DeadlineExceeded):
		failure.Reason = "The AI request exceeded its deadline."
		failure.Recovery = "Check the AI HTTP timeout and the inference and job budgets."
	case errors.Is(err, context.Canceled):
		failure.Reason = "The AI request was canceled."
		failure.Recovery = "Check whether the worker was shutting down or the job was canceled."
	case response != nil && response.StatusCode >= http.StatusBadRequest:
		failure.classifyProvider(response.StatusCode, err)
	default:
		failure.classifyConnection(err)
	}

	return failure
}

// GenerationError exposes locally classified diagnostics for logs and advisory replies.
// Provider messages, request bodies, URLs, and credentials are never retained.
// Unrecognized provider codes/types and invalid request IDs are omitted.
type GenerationError struct {
	// Reason describes the failure in locally written text safe for logs and replies.
	Reason string

	// Recovery gives the maintainer or operator a next step for this failure.
	Recovery string

	// Code holds a recognized provider error code or incomplete-response reason.
	// It is empty when neither is recognized or available.
	Code ProviderErrorCode

	// Type holds a recognized category from the provider's HTTP error response.
	// It is empty when the category is unknown or unavailable.
	Type ProviderErrorType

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
func (f *GenerationError) Error() string {
	return fmt.Sprintf("ai: %s (http_status=%d provider_code=%q provider_type=%q provider_request_id=%q)",
		f.Reason, f.StatusCode, f.Code, f.Type, f.RequestID)
}

func (f *GenerationError) isQuotaExhausted() bool {
	quotaCodes := []ProviderErrorCode{
		codeInsufficientQuota,
		codeBillingLimit,
		codeOrgSpendLimit,
		codeProjectSpendLimit,
		codeOrgUsageLimit,
	}
	hasQuotaType := f.Type == typeInsufficientQuota
	hasQuotaCode := slices.Contains(quotaCodes, f.Code)
	return hasQuotaType || hasQuotaCode
}

func (f *GenerationError) classifyConnection(err error) {
	if transport, ok := errors.AsType[net.Error](err); ok {
		f.Reason = "The connection to the AI provider failed."
		f.Recovery = "Check network connectivity, DNS, TLS, and the configured AI endpoint."
		if transport.Timeout() {
			f.Retryable = true
			f.Reason = "The AI HTTP request timed out."
			f.Recovery = "Check the AI HTTP timeout and provider availability."
			return
		}
	}

	if dns, ok := errors.AsType[*net.DNSError](err); ok {
		f.Retryable = dns.IsTemporary && !dns.IsNotFound
		return
	}

	retryableErrors := []error{
		io.EOF,
		io.ErrUnexpectedEOF,
		syscall.ECONNRESET,
		syscall.ECONNREFUSED,
		syscall.EPIPE,
	}

	f.Retryable = slices.ContainsFunc(retryableErrors, func(cause error) bool {
		return errors.Is(err, cause)
	})
}

func (f *GenerationError) classifyProvider(status int, err error) {
	f.StatusCode = status
	if apiError, ok := errors.AsType[*openai.Error](err); ok {
		f.Code = knownProviderCode(apiError.Code)
		switch kind := ProviderErrorType(apiError.Type); kind {
		case typeInvalidRequest, typeAuthentication, typePermission,
			typeRateLimit, typeServer, typeInsufficientQuota:
			f.Type = kind
		}
	}

	f.Retryable = !f.isQuotaExhausted() && slices.Contains([]int{
		http.StatusRequestTimeout, http.StatusTooManyRequests, http.StatusInternalServerError,
		http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout,
	}, status)
	f.classifyHTTP()
	f.classifyCode()
}

// Keep only safe metadata from headers received before the SDK read the body.
func (f *GenerationError) observeResponse(response *http.Response) {
	if response == nil {
		return
	}
	f.StatusCode = response.StatusCode
	f.RetryAfter = retryAfter(response.Header)
	if response.Header.Get("X-Should-Retry") == "false" {
		f.Retryable = false
	}
	if id := response.Header.Get("X-Request-ID"); providerRequestID.MatchString(id) {
		f.RequestID = id
	}
}

func (f *GenerationError) classifyHTTP() {
	switch f.StatusCode {
	case http.StatusBadRequest, http.StatusUnprocessableEntity:
		f.Reason = "The AI provider rejected the request."
		f.Recovery = "Check the provider code, model settings, and conversation input."
	case http.StatusUnauthorized:
		f.Reason = "The AI provider rejected its credentials."
		f.Recovery = "Check the configured AI credentials and restart the worker after replacing them."
	case http.StatusForbidden:
		f.Reason = "The AI provider denied access."
		f.Recovery = "Check the project's model permissions and provider access policies."
	case http.StatusNotFound:
		f.Reason = "The AI model or endpoint was not found."
		f.Recovery = "Check the configured model, AI endpoint, and project access."
	case http.StatusRequestTimeout, http.StatusGatewayTimeout:
		f.Reason = "The AI provider timed out while handling the request."
		f.Recovery = "Check provider availability and the AI request timeout."
	case http.StatusRequestEntityTooLarge:
		f.Reason = "The AI provider rejected the request as too large."
		f.Recovery = "Use a smaller contribution or a model with sufficient context capacity."
	case http.StatusTooManyRequests:
		f.Reason = "The AI provider rate limited the request."
		f.Recovery = "Check the project's rate limits and allow capacity to recover."
	default:
		if f.StatusCode >= http.StatusInternalServerError {
			f.Reason = "The AI provider encountered a server error."
			f.Recovery = "Check provider availability before sending another request."
		}
	}
}

func (f *GenerationError) classifyCode() {
	switch {
	case f.isQuotaExhausted():
		f.Reason = "The AI project's quota or spending limit was reached."
		f.Recovery = "Check the provider project's available quota and spending limits."
	case f.Code == codeContextLimit:
		f.Reason = "The supplied source exceeded the model's context window."
		f.Recovery = "Use a smaller contribution or a model with sufficient context capacity."
	case f.Code == codeInvalidReasoning:
		f.Reason = "The AI provider rejected the conversation's encrypted reasoning state."
		f.Recovery = "Check the provider's stateless conversation handling and the worker's conversation diagnostics."
	}
}

func retryAfter(header http.Header) time.Duration {
	if delay, ok := numericDelay(header.Get("Retry-After-Ms"), time.Millisecond); ok {
		return delay
	}

	value := header.Get(http.RetryAfterKey)
	if delay, ok := numericDelay(value, time.Second); ok {
		return delay
	}
	if at, err := http.ParseTime(value); err == nil {
		return max(0, time.Until(at))
	}
	return 0
}

func numericDelay(value string, unit time.Duration) (time.Duration, bool) {
	n, err := strconv.ParseFloat(value, 64)
	if errors.Is(err, strconv.ErrRange) && math.IsInf(n, 1) {
		return time.Duration(math.MaxInt64), true
	}
	if err != nil || math.IsNaN(n) || math.IsInf(n, 0) || n < 0 {
		return 0, false
	}
	nanos := math.Ceil(n * float64(unit))
	if nanos >= float64(math.MaxInt64) {
		return time.Duration(math.MaxInt64), true
	}
	return time.Duration(nanos), true
}
