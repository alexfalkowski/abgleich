package openai

import (
	"github.com/alexfalkowski/abgleich/internal/ai/internal/generation"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/option"
	"github.com/openai/openai-go/v3/responses"
	"github.com/openai/openai-go/v3/shared"
)

// NewProvider uses the configured credentials and endpoint for single-attempt
// inference. The caller owns the HTTP client's lifecycle.
func NewProvider(name, apiKey, endpoint string, connection *http.Client) *Provider {
	// Construct the service directly so only explicit worker configuration
	// supplies credentials, endpoints, and headers.
	service := responses.NewResponseService(
		option.WithAPIKey(apiKey),
		option.WithBaseURL(endpoint),
		option.WithHTTPClient(connection),
		option.WithMaxRetries(0),
	)
	return &Provider{service: &service, name: name}
}

// Provider runs conversations through the OpenAI Responses API.
type Provider struct {
	service *responses.ResponseService
	name    string
}

// Generate performs one cancellable conversation and rejects partial,
// refused, failed, empty, or unexpected output.
// Task configuration and request budgets belong to the calling feature.
func (p *Provider) Generate(ctx context.Context, prompt generation.Prompt) (*generation.Completion, error) {
	ctx, cancel := context.WithTimeoutCause(ctx, prompt.GetTimeout(), errInferenceDeadline)
	defer cancel()

	params := responses.ResponseNewParams{
		Model:        prompt.Model,
		Instructions: openai.String(prompt.Instructions),
		Input:        responses.ResponseNewParamsInputUnion{OfString: openai.String(prompt.Input)},
		Store:        openai.Bool(false),
		Background:   openai.Bool(false),
		ToolChoice: responses.ResponseNewParamsToolChoiceUnion{
			OfToolChoiceMode: openai.Opt(responses.ToolChoiceOptionsNone),
		},
	}

	if prompt.MaxOutputTokens > 0 {
		params.MaxOutputTokens = openai.Int(prompt.MaxOutputTokens)
	}

	if prompt.Effort.IsDefined() {
		params.Reasoning.Effort = shared.ReasoningEffort(prompt.Effort)
	}

	completion, err := p.generate(ctx, prompt, params)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) && errors.Is(context.Cause(ctx), errInferenceDeadline) {
			return nil, requestFailure(ctx, errInferenceDeadline, nil)
		}
		return nil, err
	}

	if strings.IsEmpty(completion.Model) {
		completion.Model = prompt.Model
	}
	completion.Provider = p.name
	return completion, nil
}

// Missing or inconsistent usage metadata must not suppress a valid summary.
func responseUsage(response *responses.Response) *generation.Usage {
	usage := response.Usage
	hasInputTokens := usage.JSON.InputTokens.Valid()
	hasOutputTokens := usage.JSON.OutputTokens.Valid()
	hasCachedTokens := usage.InputTokensDetails.JSON.CachedTokens.Valid()
	if !hasInputTokens || !hasOutputTokens || !hasCachedTokens {
		return nil
	}

	cached, written := usage.InputTokensDetails.CachedTokens, usage.InputTokensDetails.CacheWriteTokens
	validInput := usage.InputTokens >= 0
	validOutput := usage.OutputTokens >= 0
	validCached := cached >= 0 && cached <= usage.InputTokens
	if !validInput || !validOutput || !validCached {
		return nil
	}

	validWritten := written >= 0 && written <= usage.InputTokens-cached
	if !validWritten {
		return nil
	}
	return &generation.Usage{
		InputTokens:       usage.InputTokens,
		CachedInputTokens: cached,
		CacheWriteTokens:  written,
		OutputTokens:      usage.OutputTokens,
	}
}
