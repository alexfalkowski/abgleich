package ratelimit

import (
	"github.com/alexfalkowski/go-service/v4/bytes"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/io"
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/google/go-github/v93/github"
)

// IsGraphQLLimit reports whether a GraphQL error indicates throttling, even on HTTP success.
func IsGraphQLLimit(kind, message string) bool {
	return kind == "RATE_LIMITED" || rateLimitMessage(message)
}

// IsSecondary reports whether GitHub explicitly identified a secondary rate limit.
func IsSecondary(message string) bool {
	return strings.Contains(strings.ToLower(message), "secondary rate limit")
}

func tokenRenewalRateLimited(response *http.Response) bool {
	switch response.StatusCode {
	case http.StatusTooManyRequests:
		return true
	case http.StatusForbidden:
		// A stalled response body must not hide a retry deadline already in the headers.
		retryAt, _ := retryAfter(response.Header.Get(http.RetryAfterKey), time.Now())
		return !retryAt.IsZero() || response.Header.Get(github.HeaderRateRemaining) == "0" || secondaryError(response) != nil
	default:
		return false
	}
}

func rateLimitMessage(message string) bool {
	message = strings.ToLower(message)
	return strings.Contains(message, "rate limit") || strings.Contains(message, "rate_limit")
}

func secondaryError(response *http.Response) error {
	if response.StatusCode != http.StatusForbidden && response.StatusCode != http.StatusTooManyRequests {
		return nil
	}

	err := readLimitError(response)
	if _, ok := errors.AsType[*github.AbuseRateLimitError](err); ok {
		return err
	}

	// REST and GraphQL can send the message without the documentation URL the SDK expects.
	failure, ok := errors.AsType[*github.ErrorResponse](err)
	if !ok {
		return nil
	}
	if IsSecondary(failure.Message) {
		return err
	}
	for _, detail := range failure.Errors {
		if IsSecondary(detail.Message) {
			return err
		}
	}
	return nil
}

type replayBody struct {
	// Reader replays the bytes inspected for rate limits before reading the rest of the response.
	io.Reader

	// Closer releases the original response body even if the caller stops reading early.
	io.Closer
}

func readLimitError(response *http.Response) error {
	var prefix bytes.Buffer
	originalBody := response.Body

	// The SDK checks primary quota first. Hide that header on a copy so we can
	// still detect a secondary limit when both quotas are exhausted.
	snapshot := *response
	snapshot.Header = response.Header.Clone()
	snapshot.Header.Del(github.HeaderRateRemaining)
	snapshot.Body = io.NopCloser(io.TeeReader(originalBody, &prefix))
	err := github.CheckResponse(&snapshot)
	snapshot.Header = response.Header

	// Replay the bytes consumed by CheckResponse and keep the original closer.
	response.Body = &replayBody{Reader: io.MultiReader(&prefix, originalBody), Closer: originalBody}
	return err
}
