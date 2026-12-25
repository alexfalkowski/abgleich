package commands

import (
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/slices"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/alexfalkowski/go-sync"
)

const maxQueuedCommands = 4

// QueueHandler runs one attempt of a queued command and observes cancellation.
// The queue numbers attempts starting at one.
// A positive delay keeps the command queued for another run after that delay.
// A zero or negative delay removes the command. Process collects any error
// independently of the delay.
type QueueHandler func(ctx context.Context, attempt int) (delay time.Duration, err error)

// Pending describes one operation until its final attempt finishes.
type Pending[K comparable] struct {
	// QueuedAt records initial acceptance, including across retries.
	QueuedAt time.Time

	// Stage is the handler's current activity, empty before its first attempt.
	Stage string

	// Key identifies the original request even after coalescing.
	Key K
}

type queuedCommand[K comparable] struct {
	run      QueueHandler
	runAt    time.Time
	snapshot Pending[K]
	attempt  int
}

// NewQueue constructs a queue for one command's background work.
func NewQueue[K comparable]() *Queue[K] {
	return &Queue[K]{ready: make(chan scheduler.Notification, 1)}
}

// Queue holds up to four queued or running operations in memory. Callers supply
// keys for coalescing and schedule Process as one non-overlapping job.
type Queue[K comparable] struct {
	ready   chan scheduler.Notification
	pending []queuedCommand[K]
	mutex   sync.Mutex
}

// Ready signals accepted work without blocking Enqueue. Signals coalesce; the
// consumer drains Process after a signal and must not close the channel.
func (q *Queue[K]) Ready() <-chan scheduler.Notification {
	return q.ready
}

// ContainsFunc reports whether a queued or running key matches. The predicate runs
// under the queue lock and must not block or call back into the queue.
func (q *Queue[K]) ContainsFunc(matches func(K) bool) bool {
	_, ok := q.PendingFunc(matches)
	return ok
}

// PendingFunc returns a snapshot of the first queued or running match.
// The predicate has the same locking constraints as [Queue.ContainsFunc].
func (q *Queue[K]) PendingFunc(matches func(K) bool) (Pending[K], bool) {
	q.mutex.Lock()
	defer q.mutex.Unlock()

	for _, command := range q.pending {
		if matches(command.snapshot.Key) {
			return command.snapshot, true
		}
	}
	return Pending[K]{}, false
}

// SetStage records a handler's current activity for concurrent readers.
func (q *Queue[K]) SetStage(key K, stage string) {
	q.mutex.Lock()
	defer q.mutex.Unlock()

	for i := range q.pending {
		if q.pending[i].snapshot.Key == key {
			q.pending[i].snapshot.Stage = stage
			return
		}
	}
}

// Enqueue accepts work or coalesces it with an existing key. A full queue returns
// ErrInProgress. Callers normalize keys when identity ignores case.
func (q *Queue[K]) Enqueue(key K, run QueueHandler) error {
	q.mutex.Lock()
	defer q.mutex.Unlock()

	for _, command := range q.pending {
		if command.snapshot.Key == key {
			return nil
		}
	}

	if len(q.pending) == maxQueuedCommands {
		return ErrInProgress
	}

	snapshot := Pending[K]{Key: key, QueuedAt: time.Now()}
	q.pending = append(q.pending, queuedCommand[K]{snapshot: snapshot, run: run, attempt: 1})
	q.notify()

	return nil
}

// Process runs ready work serially, collecting failures and stopping on
// cancellation. Delayed work becomes eligible for a later processing budget.
func (q *Queue[K]) Process(ctx context.Context) error {
	started := time.Now()
	// A job deadline may leave requests that have not been attempted. Preserve
	// their wakeup so a notified worker can give them a fresh processing budget.
	defer func() {
		q.mutex.Lock()
		defer q.mutex.Unlock()

		if q.firstReadyCommandIndex(time.Now()) >= 0 {
			q.notify()
		}
	}()

	var failures error
	for processed := range maxQueuedCommands {
		if err := ctx.Err(); err != nil {
			return errors.Join(failures, err)
		}

		q.mutex.Lock()
		index := q.firstReadyCommandIndex(started)
		if index < 0 {
			q.mutex.Unlock()
			break
		}

		command := q.pending[index]
		q.mutex.Unlock()

		// A retry needs the full deadline of a new scheduler run. The deferred
		// notification wakes the worker when this pass has already done work.
		if command.attempt > 1 && processed > 0 {
			break
		}
		delay, err := command.run(ctx, command.attempt)
		if command.attempt > 1 {
			err = errors.Prefix("queued command retry", err)
		}
		failures = errors.Join(failures, err)

		q.mutex.Lock()
		if delay > 0 {
			q.pending[index].attempt++
			q.pending[index].runAt = time.Now().Add(delay.Duration())
			time.AfterFunc(delay, q.notify)
		} else {
			q.pending = slices.Delete(q.pending, index, index+1)
		}
		q.mutex.Unlock()

		if err := ctx.Err(); err != nil {
			return errors.Join(failures, err)
		}
	}

	return failures
}

// firstReadyCommandIndex returns the index of the first pending command with a
// run time at or before cutoff, or -1 if none qualify. The caller holds the queue lock.
func (q *Queue[K]) firstReadyCommandIndex(cutoff time.Time) int {
	for index, command := range q.pending {
		if !command.runAt.After(cutoff) {
			return index
		}
	}
	return -1
}

func (q *Queue[K]) notify() {
	select {
	case q.ready <- scheduler.Notification{}:
	default:
	}
}
