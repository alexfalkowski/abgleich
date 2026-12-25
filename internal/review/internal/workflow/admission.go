package workflow

import (
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/alexfalkowski/go-sync"
)

// Each feature owns its queue. Redelivery can reuse the same comment on the
// same revisions, while a different request for that PR must wait.
type reviewKey struct {
	pullID    string
	headSHA   string
	baseSHA   string
	commentID int64
}

func (k reviewKey) conflicts(other reviewKey) bool {
	return k.pullID == other.pullID && k != other
}

func (t *reviewTask) key() reviewKey {
	return reviewKey{
		pullID:    t.request.GetNodeID(),
		headSHA:   t.request.GetHead().GetSHA(),
		baseSHA:   t.request.GetBase().GetSHA(),
		commentID: t.comment.GetID(),
	}
}

type admission struct {
	consent consent
	mutex   sync.Mutex
}

func (a *admission) handle(ctx context.Context, event *github.IssueCommentEvent, name string, features []*Command) error {
	if len(features) == 0 {
		return commands.ErrDeclined
	}

	task, comments, err := a.consent.authorize(ctx, newReviewTask(event, name))
	if err != nil {
		return err
	}
	if task == nil {
		return commands.ErrDeclined
	}

	key := task.key()
	if busy := busyFeature(features, key); busy != nil {
		return busy.reportBusy(ctx, task, comments)
	}

	busy, err := a.queueReviews(ctx, task, comments, features, key)
	if busy == nil {
		return err
	}

	// Another delivery queued work during the history reads. Refresh consent
	// before replying to the competing request.
	current, comments, err := a.consent.authorize(ctx, task)
	if err != nil {
		return err
	}
	if current == nil {
		return commands.ErrDeclined
	}

	return busy.reportBusy(ctx, current, comments)
}

// All features decide reuse from the same history, before starting any work.
func (a *admission) queueReviews(ctx context.Context, task *reviewTask, comments []*github.IssueComment, features []*Command, key reviewKey) (*Command, error) {
	reviews, err := a.consent.github.ListReviews(ctx, task.repository, task.request)
	if err != nil {
		return nil, err
	}

	var needed []*Command
	var failures error
	for _, feature := range features {
		reuse, err := feature.reusesResult(ctx, task, comments, reviews)
		if err != nil {
			failures = errors.Join(failures, errors.Prefix(feature.profile.Name, err))
		} else if !reuse {
			needed = append(needed, feature)
		}
	}

	// Recheck every requested queue under the same lock used to enqueue.
	// Other deliveries can read GitHub concurrently but cannot interleave here.
	a.mutex.Lock()
	defer a.mutex.Unlock()

	if err := ctx.Err(); err != nil {
		return nil, errors.Join(failures, err)
	}
	if busy := busyFeature(features, key); busy != nil {
		return busy, nil
	}

	for _, feature := range needed {
		var budget provider.Budget
		err := feature.queue.Enqueue(key, func(ctx context.Context, attempt int) (time.Duration, error) {
			return feature.process(ctx, task, attempt, &budget)
		})
		if err != nil {
			failures = errors.Join(failures, errors.Prefix(feature.profile.Name, err))
		}
	}
	return nil, failures
}

func (c *Command) reusesResult(ctx context.Context, task *reviewTask, comments []*github.IssueComment, reviews []*github.PullRequestReview) (bool, error) {
	session := c.history(task)

	exists, view, err := session.ReadResults(ctx, comments, reviews)
	if err != nil || exists || task.command != ReviewCommand {
		return exists, err
	}

	return session.ReusesAggregateResult(ctx, view, task.comment.GetCreatedAt().Time)
}

func busyFeature(features []*Command, key reviewKey) *Command {
	for _, feature := range features {
		if feature.queue.ContainsFunc(key.conflicts) {
			return feature
		}
	}
	return nil
}
