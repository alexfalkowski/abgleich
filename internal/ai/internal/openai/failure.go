package openai

import (
	"io"
	"math"
	"net"
	"regexp"
	"strconv"
	"syscall"

	"github.com/alexfalkowski/abgleich/internal/ai/internal/generation"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/responses"
)

func knownProviderCode(code string) generation.ErrorCode {
	// These are protocol identifiers, never arbitrary provider text echoed from input.
	providerCode := generation.ErrorCode(code)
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

const (
	codeContextLimit      generation.ErrorCode = "context_length_exceeded"
	codeInvalidReasoning  generation.ErrorCode = "invalid_encrypted_content"
	codeInvalidKey        generation.ErrorCode = "invalid_api_key"
	codeModelNotFound     generation.ErrorCode = "model_not_found"
	codeRateLimit         generation.ErrorCode = generation.ErrorCode(responses.ResponseErrorCodeRateLimitExceeded)
	codeInsufficientQuota generation.ErrorCode = "insufficient_quota"
	codeBillingLimit      generation.ErrorCode = "billing_hard_limit_reached"
	codeServerError       generation.ErrorCode = generation.ErrorCode(responses.ResponseErrorCodeServerError)
	codeServerOverloaded  generation.ErrorCode = "server_is_overloaded"
	codeSlowDown          generation.ErrorCode = "slow_down"
	codeOrgSpendLimit     generation.ErrorCode = "organization_spend_limit_exceeded"
	codeProjectSpendLimit generation.ErrorCode = "project_spend_limit_exceeded"
	codeOrgUsageLimit     generation.ErrorCode = "organization_usage_limit_exceeded"
	codeInvalidPrompt     generation.ErrorCode = generation.ErrorCode(responses.ResponseErrorCodeInvalidPrompt)
	codeContentFilter     generation.ErrorCode = "content_filter"
	codeMaxOutputTokens   generation.ErrorCode = "max_output_tokens"
	codeMaxMessages       generation.ErrorCode = "max_messages"
)

const (
	typeInvalidRequest    generation.ErrorType = "invalid_request_error"
	typeAuthentication    generation.ErrorType = "authentication_error"
	typePermission        generation.ErrorType = "permission_error"
	typeRateLimit         generation.ErrorType = "rate_limit_error"
	typeServer            generation.ErrorType = "server_error"
	typeInsufficientQuota generation.ErrorType = "insufficient_quota"
)

var (
	providerRequestID    = regexp.MustCompile(`^req_[a-fA-F0-9]{32}$`)
	errInferenceDeadline = errors.New("ai: inference deadline exceeded")
)

func requestFailure(ctx context.Context, err error, response *http.Response) *generation.Error {
	failure := &generation.Error{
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
		classifyProvider(failure, response.StatusCode, err)
	default:
		classifyConnection(failure, err)
	}

	return failure
}

func isQuotaExhausted(f *generation.Error) bool {
	quotaCodes := []generation.ErrorCode{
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

func classifyConnection(f *generation.Error, err error) {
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

func classifyProvider(f *generation.Error, status int, err error) {
	f.StatusCode = status
	if apiError, ok := errors.AsType[*openai.Error](err); ok {
		f.Code = knownProviderCode(apiError.Code)
		switch kind := generation.ErrorType(apiError.Type); kind {
		case typeInvalidRequest, typeAuthentication, typePermission,
			typeRateLimit, typeServer, typeInsufficientQuota:
			f.Type = kind
		}
	}

	f.Retryable = !isQuotaExhausted(f) && slices.Contains([]int{
		http.StatusRequestTimeout, http.StatusTooManyRequests, http.StatusInternalServerError,
		http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout,
	}, status)
	classifyHTTP(f)
	classifyCode(f)
}

// Keep only safe metadata from headers received before the SDK read the body.
func observeResponse(f *generation.Error, response *http.Response) {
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

func classifyHTTP(f *generation.Error) {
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

func classifyCode(f *generation.Error) {
	switch {
	case isQuotaExhausted(f):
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
