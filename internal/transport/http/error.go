package http

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/pr"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/status"
)

func (h *Handler) error(err error) error {
	if errors.Is(err, commands.ErrCommandInProgress) {
		return status.Error(http.StatusServiceUnavailable, commands.ErrCommandInProgress.Error())
	}

	if errors.Is(err, commands.ErrWriteAccessRequired) {
		return status.Error(http.StatusForbidden, commands.ErrWriteAccessRequired.Error())
	}
	if errors.Is(err, pr.ErrWriteAccessRequired) {
		return status.Error(http.StatusForbidden, pr.ErrWriteAccessRequired.Error())
	}

	if errors.Is(err, commands.ErrPullRequestChanged) {
		return status.Error(http.StatusConflict, commands.ErrPullRequestChanged.Error())
	}

	// The SDK can defer a request from cached quota before the transport runs.
	// SafeError preserves any HTTP status already supplied by the transport.
	if github.IsRateLimited(err) {
		return status.SafeError(http.StatusTooManyRequests, err)
	}

	return status.SafeError(http.StatusServiceUnavailable, err)
}
