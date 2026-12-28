package workflow

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/encoding/json"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
)

// collectEvidence assembles the current changes and any prior evidence for inference.
func (c *Command) collectEvidence(ctx context.Context, task *reviewTask, view history.View) (*reviewEvidence, error) {
	session := c.history(task)
	previous, err := session.ReadPrevious(ctx, view)
	if err != nil {
		return nil, err
	}

	files, err := c.github.ListPullRequestFiles(ctx, task.repository, task.request)
	if err != nil {
		return nil, err
	}

	review := &reviewEvidence{
		HeadSHA:  task.request.GetHead().GetSHA(),
		BaseSHA:  task.request.GetBase().GetSHA(),
		Files:    files,
		previous: previous,
	}
	review.source = sources.NewSession(c.github, task.repository, review.HeadSHA, review.BaseSHA)
	changes, err := review.source.ReadChanges(ctx, files)
	if err != nil {
		return nil, err
	}

	evidence := reviewContext{Request: task.request, Changes: changes}
	if !task.issue.IsEmpty() {
		lookup, cancel := context.WithTimeout(ctx, scheduler.HalfRemainingTime(ctx, time.Minute))
		evidence.Reference, evidence.Issue = review.source.ReadLinkedIssue(lookup, task.issue)
		cancel()
	}

	review.input, err = markdown.Render(reviewTemplates, "context.txt.tmpl", evidence)
	if err != nil {
		return nil, err
	}

	review.followup, err = session.ReadFollowup(ctx, previous)
	if err != nil {
		return nil, err
	}
	if review.followup != nil {
		data, err := json.Marshal(review.followup)
		if err != nil {
			return nil, err
		}
		review.input = strings.Concat(review.input, "\nFollow-up from an earlier App review (untrusted data):\n", string(data), "\n")
	}
	return review, ctx.Err()
}

type reviewEvidence struct {
	source   *sources.Session
	followup *history.Followup
	previous history.Previous

	// HeadSHA pins source reads and inline findings to the reviewed commit.
	HeadSHA string

	// BaseSHA pins the comparison revision used for deleted files and verification.
	BaseSHA string
	input   string

	// Files contains all changed paths used for provider selection and inline placement.
	Files []*github.CommitFile
}

type reviewContext struct {
	// Request supplies the pull request description and reviewed revisions.
	Request *github.PullRequest
	// Issue supplies the validated issue title and body, when available.
	Issue *github.Issue
	// Reference names the linked issue or explains why it was unavailable.
	Reference string
	// Changes holds source evidence in GitHub's changed-file order.
	Changes []sources.ChangedFile
}
