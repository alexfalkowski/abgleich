package ratelimit

import (
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/slices"
	"github.com/google/go-github/v93/github"
)

// ErrLimited marks GitHub API throttling, including requests deferred by the client.
var ErrLimited = errors.New("github: rate limit reached")

// IsLimited recognizes throttling from GitHub API calls and installation token renewal,
// including when it is joined with other failures.
func IsLimited(err error) bool {
	if errors.Is(err, ErrLimited) {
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
