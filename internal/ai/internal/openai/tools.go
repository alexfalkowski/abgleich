package openai

import (
	"fmt"
	"math"

	"github.com/alexfalkowski/abgleich/internal/ai/internal/generation"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/encoding/json"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/option"
	"github.com/openai/openai-go/v3/responses"
)

const (
	itemFunctionCall = "function_call"
	itemMessage      = "message"
	itemReasoning    = "reasoning"
	contentText      = "output_text"
)

func (p *Provider) generate(ctx context.Context, prompt generation.Prompt, params responses.ResponseNewParams) (*generation.Completion, error) {
	c := &conversation{
		provider: p, prompt: prompt, params: params, usage: &generation.Usage{},
		tools: make(map[string]generation.Tool), seen: make(map[string]bool),
		input: responses.ResponseInputParam{responses.ResponseInputItemParamOfMessage(prompt.Input, responses.EasyInputMessageRoleUser)},
	}

	if err := c.configureTools(); err != nil {
		return nil, err
	}

	for {
		response, err := c.request(ctx)
		if err != nil {
			return nil, err
		}

		requested, err := c.accept(response)
		if err != nil {
			return nil, err
		}

		if len(requested) == 0 {
			if strings.IsEmpty(strings.TrimSpace(response.OutputText())) {
				return nil, &generation.Error{
					Reason:   "The AI provider returned an empty answer.",
					Recovery: "Check provider availability and model settings.",
					Turn:     c.turn,
				}
			}

			return &generation.Completion{
				Text: response.OutputText(), Model: response.Model,
				Usage: c.usage,
			}, nil
		}

		if err := c.call(ctx, requested); err != nil {
			return nil, err
		}
	}
}

// conversation owns only provider protocol state; features own tool authority.
type conversation struct {
	params   responses.ResponseNewParams
	provider *Provider
	tools    map[string]generation.Tool
	seen     map[string]bool
	usage    *generation.Usage
	input    responses.ResponseInputParam
	prompt   generation.Prompt
	turn     int
}

func (c *conversation) configureTools() error {
	for _, tool := range c.prompt.Tools {
		if _, exists := c.tools[tool.Name]; exists || strings.IsEmpty(tool.Name) || tool.Call == nil {
			return errors.New("ai: invalid tool definition")
		}

		c.tools[tool.Name] = tool
		const strictSchema = true
		definition := responses.ToolParamOfFunction(tool.Name, tool.Parameters, strictSchema)
		definition.OfFunction.Description = openai.String(tool.Description)

		c.params.Tools = append(c.params.Tools, definition)
	}

	if len(c.tools) > 0 {
		c.params.ToolChoice = responses.ResponseNewParamsToolChoiceUnion{OfToolChoiceMode: openai.Opt(responses.ToolChoiceOptionsAuto)}
		c.params.Include = []responses.ResponseIncludable{responses.ResponseIncludableReasoningEncryptedContent}
	}

	return nil
}

func (c *conversation) request(ctx context.Context) (*responses.Response, error) {
	if c.prompt.BeforeRequest != nil {
		if err := c.prompt.BeforeRequest(ctx); err != nil {
			return nil, fmt.Errorf("ai: check consent before provider turn %d: %w", c.turn+1, err)
		}
	}

	if len(c.tools) > 0 {
		c.params.Input = responses.ResponseNewParamsInputUnion{OfInputItemList: c.input}
	}

	c.turn++

	var raw *http.Response
	response, err := c.provider.service.New(ctx, c.params, option.WithResponseInto(&raw))
	if cause := context.Cause(ctx); cause != nil {
		err = cause
	}

	var failure *generation.Error
	if err != nil {
		failure = requestFailure(ctx, err, raw)
	} else {
		failure = validateResponse(response)
	}
	if failure != nil {
		observeResponse(failure, raw)
		failure.Turn = c.turn
		return nil, failure
	}

	return response, nil
}

func (c *conversation) accept(response *responses.Response) ([]responses.ResponseFunctionToolCall, error) {
	c.recordUsage(responseUsage(response))

	var requested []responses.ResponseFunctionToolCall
	for _, output := range response.Output {
		switch output.Type {
		case itemFunctionCall:
			call := output.AsFunctionCall()
			if err := c.validateCall(call); err != nil {
				return nil, err
			}

			requested = append(requested, call)
		case itemMessage:
			for _, content := range output.AsMessage().Content {
				if content.Type != contentText {
					return nil, &generation.Error{
						Reason:   "The AI provider refused the request or returned unexpected content.",
						Recovery: "Check the model's supported capabilities and content policies.",
						Turn:     c.turn,
					}
				}
			}
		case itemReasoning:
		default:
			return nil, &generation.Error{
				Reason:   "The AI provider returned an unsupported response item.",
				Recovery: "Check the model's supported capabilities and the worker's provider integration.",
				Turn:     c.turn,
			}
		}

		if err := c.remember(output); err != nil {
			return nil, err
		}
	}

	return requested, nil
}

// remember preserves reasoning, encrypted content, and tool-call identities
// across stateless requests using the SDK's response-to-input conversion.
func (c *conversation) remember(output responses.ResponseOutputItemUnion) error {
	if len(c.tools) == 0 {
		return nil
	}

	var item responses.ResponseInputItemUnion
	if err := json.Unmarshal(strings.Bytes(output.RawJSON()), &item); err != nil {
		return &generation.Error{
			Reason:   "The AI provider returned an invalid conversation item.",
			Recovery: "Check the model's supported responses and the worker's provider integration.",
			Turn:     c.turn,
		}
	}

	c.input = append(c.input, item.ToParam())

	return nil
}

func (c *conversation) validateCall(call responses.ResponseFunctionToolCall) error {
	_, registered := c.tools[call.Name]
	missingCallID := strings.IsEmpty(call.CallID)
	hasNamespace := !strings.IsEmpty(call.Namespace)
	duplicate := c.seen[call.CallID]
	if !registered || missingCallID || call.Async || hasNamespace || duplicate {
		return &generation.Error{
			Reason:   "The AI provider returned an unexpected or duplicate tool call.",
			Recovery: "Check the model's supported tools and the worker's provider integration.",
			Turn:     c.turn,
		}
	}

	c.seen[call.CallID] = true

	return nil
}

func (c *conversation) call(ctx context.Context, requested []responses.ResponseFunctionToolCall) error {
	for _, call := range requested {
		if err := ctx.Err(); err != nil {
			return err
		}

		result, err := c.tools[call.Name].Call(ctx, call.Arguments)
		if err != nil {
			return fmt.Errorf("ai: source tool %s after provider turn %d: %w", call.Name, c.turn, err)
		}

		item := responses.ResponseInputItemParamOfFunctionCallOutput(result)
		item.OfFunctionCallOutput.CallID = openai.String(call.CallID)
		c.input = append(c.input, item)
	}

	return nil
}

func (c *conversation) recordUsage(current *generation.Usage) {
	if c.usage == nil {
		return
	}

	if current == nil || c.usage.InputTokens > math.MaxInt64-current.InputTokens || c.usage.OutputTokens > math.MaxInt64-current.OutputTokens {
		c.usage = nil
		return
	}

	c.usage.InputTokens += current.InputTokens
	c.usage.CachedInputTokens += current.CachedInputTokens
	c.usage.CacheWriteTokens += current.CacheWriteTokens
	c.usage.OutputTokens += current.OutputTokens
}

func validateResponse(response *responses.Response) *generation.Error {
	if response == nil {
		return &generation.Error{Reason: "The AI provider returned no response.", Recovery: "Check provider availability and the AI endpoint."}
	}

	isCompleted := response.Status == responses.ResponseStatusCompleted
	responseCode := generation.ErrorCode(response.Error.Code)
	hasErrorCode := responseCode.IsDefined()
	hasErrorMessage := !strings.IsEmpty(response.Error.Message)
	if !isCompleted || hasErrorCode || hasErrorMessage {
		var code generation.ErrorCode
		if response.Status == responses.ResponseStatusIncomplete {
			code = knownProviderCode(response.IncompleteDetails.Reason)
		} else {
			code = knownProviderCode(responseCode.String())
		}

		failure := &generation.Error{
			Reason: "The AI provider returned an incomplete or failed response.", Code: code,
			Recovery: "Check the provider code and model settings before sending another request.",
		}
		if slices.Contains([]generation.ErrorCode{codeRateLimit, codeServerError, codeServerOverloaded, codeSlowDown}, code) {
			failure.Retryable = true
		}
		return failure
	}

	return nil
}
