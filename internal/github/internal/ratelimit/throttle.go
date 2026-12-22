package ratelimit

import (
	"math"
	"regexp"
	"strconv"

	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/body"
	"github.com/alexfalkowski/go-service/v3/net/http/status"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	"github.com/alexfalkowski/go-service/v3/time"
	"github.com/alexfalkowski/go-sync"
	"github.com/google/go-github/v93/github"
)

const (
	installationRequest        context.Key = "github installation request"
	installationRenewalRequest context.Key = "github installation renewal request"
)

const (
	fallbackDelay        = time.Minute
	maxRetryAfterSeconds = uint64(math.MaxInt64 / time.Second)
)

var (
	githubRequestID = regexp.MustCompile(`(?i)^[0-9a-f]{1,16}(:[0-9a-f]{1,16}){4}$`)
	quotaNumber     = regexp.MustCompile(`^[0-9]{1,19}$`)
)

// WithInstallation marks a request authenticated with an installation token.
func WithInstallation(ctx context.Context) context.Context {
	return context.WithValue(ctx, installationRequest, true)
}

// WithTokenRenewal marks an App request that acquires an installation token.
func WithTokenRenewal(ctx context.Context) context.Context {
	return context.WithValue(ctx, installationRenewalRequest, true)
}

// NewThrottle sends requests through upstream and shares the pool's idle connection cleanup.
func NewThrottle(pool *http.Transport, upstream http.RoundTripper, log *logger.Logger) *Throttle {
	return &Throttle{Transport: pool, upstream: upstream, logger: log}
}

// Throttle pauses installation API calls after secondary limits and throttled token renewals.
type Throttle struct {
	// Transport exposes the underlying pool for lifecycle cleanup.
	*http.Transport
	upstream http.RoundTripper
	logger   *logger.Logger
	resumeAt time.Time
	mu       sync.Mutex
}

// RoundTrip applies the shared cooldown to installation requests and token renewals.
func (t *Throttle) RoundTrip(req *http.Request) (*http.Response, error) {
	ctx := req.Context()
	if ctx.Value(installationRenewalRequest) != nil {
		return t.roundTripTokenRenewal(req)
	}
	if ctx.Value(installationRequest) == nil {
		return t.upstream.RoundTrip(req)
	}
	if err := t.checkRequest(ctx, req); err != nil {
		body.Close(req.Body)
		return nil, err
	}

	response, err := t.upstream.RoundTrip(req)
	if err != nil {
		return response, err
	}
	if limit := secondaryError(response); limit != nil {
		defer body.Close(response.Body)

		t.Pause(ctx, response)
		// LocalError prevents a configured retry of the throttled status.
		return nil, status.LocalError(status.SafeError(response.StatusCode, errors.Join(ErrLimited, limit)))
	}
	return response, nil
}

// Check reports whether token acquisition can proceed without ending the cooldown.
func (t *Throttle) Check(ctx context.Context) error {
	return t.checkRequest(ctx, nil)
}

// Pause extends the cooldown using GitHub's retry and quota reset headers.
func (t *Throttle) Pause(ctx context.Context, response *http.Response) {
	now := time.Now()
	headers := response.Header
	retryAt, delay := retryAfter(headers.Get("Retry-After"), now)
	remaining := quotaNumber.FindString(headers.Get(github.HeaderRateRemaining))
	reset := quotaNumber.FindString(headers.Get(github.HeaderRateReset))
	until := resumeTime(now, retryAt, remaining, reset)

	t.mu.Lock()
	defer t.mu.Unlock()

	if until.After(t.resumeAt) {
		t.resumeAt = until
	}
	t.logger.LogAttrs(ctx, logger.LevelWarn, logger.NewMessage("paused GitHub installation requests", nil),
		logger.String("resume_at", t.resumeAt.Format(time.RFC3339Nano)), logger.Int("http_status", response.StatusCode),
		logger.String("github_request_id", githubRequestID.FindString(headers.Get(github.HeaderRequestID))),
		logger.String("retry_after", delay), logger.String("rate_limit_remaining", remaining), logger.String("rate_limit_reset", reset))
}

func (t *Throttle) roundTripTokenRenewal(req *http.Request) (*http.Response, error) {
	ctx := req.Context()
	if err := t.Check(ctx); err != nil {
		body.Close(req.Body)
		return nil, err
	}

	response, err := t.upstream.RoundTrip(req)
	if err != nil || !tokenRenewalRateLimited(response) {
		return response, err
	}
	defer body.Close(response.Body)

	t.Pause(ctx, response)
	return nil, status.LocalError(status.SafeError(response.StatusCode, ErrLimited))
}

// Only an authenticated request can end the pause. Token acquisition also
// checks the deadline, before it knows whether the API request can proceed.
func (t *Throttle) checkRequest(ctx context.Context, request *http.Request) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	if time.Now().Before(t.resumeAt) {
		return status.LocalError(status.SafeError(http.StatusTooManyRequests, ErrLimited))
	}
	if request != nil && !t.resumeAt.IsZero() {
		t.logger.Log(ctx, logger.NewMessage("resumed GitHub installation requests", nil),
			logger.String("resume_at", t.resumeAt.Format(time.RFC3339Nano)),
			logger.String("http.request.method", strings.ToLower(request.Method)), logger.String("url.path", request.URL.EscapedPath()))
		t.resumeAt = time.Time{}
	}
	return nil
}

func resumeTime(now, retryAt time.Time, remaining, reset string) time.Time {
	if remaining == "0" {
		seconds, err := strconv.ParseInt(reset, 10, 64)
		resetAt := time.Unix(seconds)
		if err == nil && resetAt.After(now) && resetAt.After(retryAt) {
			return resetAt
		}
	}
	if !retryAt.IsZero() {
		return retryAt
	}
	return now.Add(fallbackDelay.Duration())
}

func retryAfter(header string, now time.Time) (time.Time, string) {
	if seconds, err := strconv.ParseUint(header, 10, 64); err == nil && seconds <= maxRetryAfterSeconds {
		return now.Add((time.Duration(seconds) * time.Second).Duration()), strconv.FormatUint(seconds, 10)
	}

	if retryAt, err := http.ParseTime(header); err == nil && retryAt.After(now) {
		return retryAt, retryAt.UTC().Format(http.TimeFormat)
	}
	return time.Time{}, ""
}
