package github

import "github.com/alexfalkowski/abgleich/internal/github/internal/api"

// ErrRateLimited re-exports [api.ErrRateLimited] for callers handling throttling.
var ErrRateLimited = api.ErrRateLimited

// IsRateLimited reports whether the GitHub API client classified err as throttling.
func IsRateLimited(err error) bool {
	return api.IsRateLimited(err)
}
