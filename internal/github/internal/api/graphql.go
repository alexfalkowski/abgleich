package api

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/ratelimit"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/media"
)

// GraphQL sends one operation through the installation client. Callers validate
// GraphQL errors and response identity before accepting the result.
func (c *Client) GraphQL[T any](ctx context.Context, body any) (T, Errors, error) {
	var response GraphQLResponse[T]
	request, err := c.installation.NewRequest(ctx, http.MethodPost, "graphql", body)
	if err != nil {
		return response.Data, nil, err
	}

	request.Header.Set(http.AcceptKey, media.JSON)
	result, err := c.installation.Do(request, &response)
	if err != nil || result.StatusCode != http.StatusOK {
		return response.Data, response.Errors, err
	}
	for _, failure := range response.Errors {
		if ratelimit.IsSecondary(failure.Message) {
			c.limit.Pause(ctx, result.Response)
			break
		}
	}
	return response.Data, response.Errors, nil
}

// GraphQLResponse contains the operation data and any errors reported by GitHub.
type GraphQLResponse[T any] struct {
	// Data contains the fields selected by the operation.
	Data T `json:"data"`

	// Errors may accompany data even when the HTTP request succeeds.
	Errors Errors `json:"errors"`
}

// Errors contains GraphQL failures that may accompany data even on HTTP success.
type Errors []struct {
	// Message contains the failure explanation included in the joined service error.
	Message string `json:"message"`

	// Type classifies the GraphQL failure, including RATE_LIMITED responses.
	Type string `json:"type"`
}

// Validate joins reported failures and includes [ratelimit.ErrLimited] for rate limits.
// It returns nil when Errors is empty or nil.
func (e Errors) Validate() error {
	var failures error
	for _, failure := range e {
		failures = errors.Join(failures, errors.Prefix("github", errors.New(failure.Message)))

		if ratelimit.IsGraphQLLimit(failure.Type, failure.Message) {
			failures = errors.Join(failures, ratelimit.ErrLimited)
		}
	}

	return failures
}
