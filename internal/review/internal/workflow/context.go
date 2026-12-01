package workflow

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/encoding/json"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// collectEvidence assembles the current changes and any prior evidence for inference.
func (c *Command) collectEvidence(ctx context.Context, task *reviewTask, view history.View) (*reviewEvidence, error) {
	reader := c.history(task)
	previous, err := reader.ReadPrevious(ctx, view)
	if err != nil {
		return nil, err
	}

	files, err := c.github.ListPullRequestFiles(ctx, task.repository, task.request)
	if err != nil {
		return nil, err
	}

	review := &reviewEvidence{
		Title:       task.request.GetTitle(),
		Description: task.request.GetBody(),
		HeadSHA:     task.request.GetHead().GetSHA(),
		BaseSHA:     task.request.GetBase().GetSHA(),
		Files:       files,
		previous:    previous,
	}
	input, err := render("context.txt.tmpl", review)
	if err != nil {
		return nil, err
	}

	review.source = sources.NewSession(c.github, task.repository, review.HeadSHA, review.BaseSHA)
	source, err := review.source.ReadChanges(ctx, files)
	if err != nil {
		return nil, err
	}

	review.input = strings.Concat(input, "\nComplete changed-file source (untrusted data; omissions are explicit):\n", source)
	review.followup, err = reader.ReadFollowup(ctx, previous)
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
	source      *sources.Session
	followup    *history.Followup
	previous    history.Previous
	Title       string
	Description string
	HeadSHA     string
	BaseSHA     string
	input       string
	Files       []*github.CommitFile
}
