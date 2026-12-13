package github

import (
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/media"
)

const graphQLRateLimited = "RATE_LIMITED"

// graphql sends one operation through the installation client. Callers validate
// GraphQL errors and response identity before accepting the result.
func (c *Client) graphql[T any](ctx context.Context, body any) (T, Errors, error) {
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
		if secondaryLimitMessage(failure.Message) {
			c.limit.pause(ctx, result.Response)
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

// Validate joins reported failures and includes [ErrRateLimited] for rate limits.
// It returns nil when Errors is empty or nil.
func (e Errors) Validate() error {
	var failures error
	for _, failure := range e {
		failures = errors.Join(failures, errors.Prefix("github", errors.New(failure.Message)))

		if failure.Type == graphQLRateLimited || rateLimitMessage(failure.Message) {
			failures = errors.Join(failures, ErrRateLimited)
		}
	}

	return failures
}
