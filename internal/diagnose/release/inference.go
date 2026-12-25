package release

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/encoding/json"
	"github.com/alexfalkowski/go-service/v3/strings"
)

func (c *Command) assess(ctx context.Context, task *releaseTask, report releaseReport) (*assessment, error) {
	if report.Deployment.Update.Value.ID == 0 && report.Logs.State != "observed" {
		return &assessment{}, nil
	}

	input, err := markdown.Render(releaseTemplates, "evidence.txt.tmpl", report)
	if err != nil {
		return nil, err
	}

	current, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return nil, err
	}
	timeout := ai.InferenceTimeout(ctx)
	if timeout <= 0 {
		return &assessment{}, nil
	}

	completion, err := c.provider.Generate(ctx, ai.Prompt{
		Task: commandName, Model: c.config.Model, Effort: c.config.Effort,
		Instructions: instructions, Input: input, Timeout: timeout, MaxOutputTokens: 2048,
	})
	var result assessment
	if err == nil {
		result = decodeAssessment(completion.Text)
	}
	return &result, nil
}

type assessment struct {
	// Summary explains what the deployment and log evidence show about the release.
	Summary string `json:"summary"`

	// NextStep recommends a follow-up action. Both fields are required to publish the assessment.
	NextStep string `json:"next_step"`
}

func decodeAssessment(raw string) assessment {
	var result assessment
	if err := json.Unmarshal(strings.Bytes(raw), &result); err != nil {
		return assessment{}
	}

	result.Summary = strings.TrimSpace(result.Summary)
	result.NextStep = strings.TrimSpace(result.NextStep)
	if strings.IsAnyEmpty(result.Summary, result.NextStep) {
		return assessment{}
	}

	result.Summary = markdown.Inert(result.Summary)
	result.NextStep = markdown.Inert(result.NextStep)
	return result
}
