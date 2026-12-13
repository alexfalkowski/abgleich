package api

import (
	"github.com/alexfalkowski/go-service/v3/bytes"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/io"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/google/go-github/v93/github"
)

// ErrRateLimited marks GitHub API throttling, including requests deferred by the client.
var ErrRateLimited = errors.New("github: rate limit reached")

// IsRateLimited recognizes throttling from GitHub API calls and installation token renewal,
// including when it is joined with other failures.
func IsRateLimited(err error) bool {
	if errors.Is(err, ErrRateLimited) {
		return true
	}

	if _, ok := errors.AsType[*github.RateLimitError](err); ok {
		return true
	}

	if _, ok := errors.AsType[*github.AbuseRateLimitError](err); ok {
		return true
	}

	return hasRateLimitedResponse(err)
}

func hasRateLimitedResponse(err error) bool {
	if matchesRateLimitedResponse(err) {
		return true
	}
	if joined, ok := err.(interface{ Unwrap() []error }); ok {
		return slices.ContainsFunc(joined.Unwrap(), hasRateLimitedResponse)
	}
	if wrapped, ok := err.(interface{ Unwrap() error }); ok {
		return hasRateLimitedResponse(wrapped.Unwrap())
	}
	return false
}

func matchesRateLimitedResponse(err error) bool {
	switch cause := err.(type) { //nolint:errorlint // The caller visits each wrapped cause separately.
	case *github.ErrorResponse:
		return apiRateLimited(cause)
	case interface{ As(target any) bool }:
		var api *github.ErrorResponse
		return cause.As(&api) && apiRateLimited(api)
	default:
		return false
	}
}

func apiRateLimited(response *github.ErrorResponse) bool {
	if response == nil || response.Response == nil {
		return false
	}

	tooManyRequests := response.Response.StatusCode == http.StatusTooManyRequests
	forbiddenRateLimit := response.Response.StatusCode == http.StatusForbidden && rateLimitMessage(response.Message)

	return tooManyRequests || forbiddenRateLimit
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
	if secondaryLimitMessage(failure.Message) {
		return err
	}
	for _, detail := range failure.Errors {
		if secondaryLimitMessage(detail.Message) {
			return err
		}
	}
	return nil
}

func secondaryLimitMessage(message string) bool {
	return strings.Contains(strings.ToLower(message), "secondary rate limit")
}

type replayBody struct {
	io.Reader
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
