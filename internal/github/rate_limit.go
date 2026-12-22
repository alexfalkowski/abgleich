package github

import "github.com/alexfalkowski/abgleich/internal/github/internal/ratelimit"

// ErrRateLimited re-exports [ratelimit.ErrLimited] for callers handling throttling.
var ErrRateLimited = ratelimit.ErrLimited

// IsRateLimited reports whether the GitHub API client classified err as throttling.
func IsRateLimited(err error) bool {
	return ratelimit.IsLimited(err)
}
