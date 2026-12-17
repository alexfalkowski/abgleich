package release

import (
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/strings"
)

type releaseReport struct {
	// MergeSHA identifies the merge commit used for both deployment lookups.
	MergeSHA string
	// Marker lets the worker recognize its reply if GitHub redelivers the request.
	Marker string
	// Target names the application and version, or is empty for an ambiguous release.
	Target releaseTarget
	// Assessment holds the model's advice while the Pulumi evidence still supports it.
	Assessment assessment
	// Deployment holds the latest Pulumi and CircleCI results for the merge commit.
	Deployment deployment
	// Logs holds version-matched Einblick evidence or a notice explaining its absence.
	Logs releaseLogs
	// RequestID identifies the comment that requested diagnosis.
	RequestID int64
}

func (c *Command) process(ctx context.Context, task *releaseTask) error {
	report := releaseReport{
		Target: task.target, MergeSHA: task.pull.GetMergeCommitSHA(), Marker: resultMarker(task.comment),
		RequestID: task.comment.GetID(),
	}
	if strings.IsEmpty(task.target.Service) {
		return c.publish(ctx, task, report)
	}

	current, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return err
	}

	report.Deployment, err = c.deployment(ctx, current.repo, current.pull.GetMergeCommitSHA())
	if err != nil {
		return err
	}

	logs, err := c.releaseLogs(ctx, current, report.Deployment.Update.Value)
	if err != nil || logs == nil {
		return err
	}
	report.Logs = *logs

	result, err := c.assess(ctx, current, report)
	if err != nil || result == nil {
		return err
	}
	report.Assessment = *result

	return c.finish(ctx, current, report)
}

func (c *Command) finish(ctx context.Context, task *releaseTask, report releaseReport) error {
	latest, err := c.deployment(ctx, task.repo, task.pull.GetMergeCommitSHA())
	if err != nil {
		return err
	}
	previous := report.Deployment.Update.Value
	update := latest.Update.Value
	sameWindow := previous.StartedAt.Equal(update.StartedAt) && previous.CompletedAt.Equal(update.CompletedAt)
	sameRollout := previous.ID == update.ID && sameWindow
	if !sameRollout {
		report.Logs = report.rolloutChangeNotice(latest)
	}
	if !sameRollout || previous.Status != update.Status || previous.Conclusion != update.Conclusion {
		report.Assessment = assessment{}
	}
	report.Deployment = latest

	return c.publish(ctx, task, report)
}

func (r releaseReport) rolloutChangeNotice(latest deployment) releaseLogs {
	// A failed lookup cannot establish that the deployment changed.
	if r.Deployment.Update.Err != nil || latest.Update.Err != nil {
		return releaseLogs{}
	}
	if r.Logs.State == "observed" && !strings.IsEmpty(r.Assessment.Summary) {
		return releaseLogs{State: "discarded"}
	}
	return releaseLogs{State: "changed"}
}

// recheck stops work when consent or the merge changed or an App reply already exists.
func (c *Command) recheck(ctx context.Context, task *releaseTask) (*releaseTask, error) {
	current, history, err := c.authorize(ctx, task)
	if err != nil || current == nil {
		return nil, err
	}
	if c.hasDiagnosis(current.comment, history) {
		return nil, nil
	}
	return current, nil
}

func (c *Command) publish(ctx context.Context, task *releaseTask, report releaseReport) error {
	body, err := markdown.Render(releaseTemplates, "release.md.tmpl", report)
	if err != nil {
		return err
	}

	current, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return err
	}

	return c.github.AddComment(ctx, current.repo, current.pull.GetNumber(), body)
}
