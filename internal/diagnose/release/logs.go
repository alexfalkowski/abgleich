package release

import (
	"fmt"

	v1 "github.com/alexfalkowski/abgleich/internal/diagnose/internal/einblick/v1"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/pulumi"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
	common "go.opentelemetry.io/proto/otlp/common/v1"
	logs "go.opentelemetry.io/proto/otlp/logs/v1"
	"google.golang.org/protobuf/types/known/timestamppb"
)

const (
	telemetryLookahead = 5 * time.Minute
	maxLogExampleBytes = 16 * 1024
)

func (c *Command) releaseLogs(ctx context.Context, task *releaseTask, update pulumi.Update) (*releaseLogs, error) {
	if c.telemetry == nil {
		return &releaseLogs{}, nil
	}
	start, end := rolloutWindow(update, task.pull.GetMergedAt().Time)
	if start.Unix() < 0 || !start.Before(end) {
		return &releaseLogs{State: "window"}, nil
	}

	current, err := c.recheck(ctx, task)
	if err != nil || current == nil {
		return nil, err
	}

	query := &v1.ListLogsRequest{
		StartTime: timestamppb.New(start), EndTime: timestamppb.New(end), Service: current.target.Service, Severity: "ERROR",
	}

	timeout := scheduler.HalfRemainingTime(ctx, c.config.GetTimeout()/2)
	lookup, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	logs, err := c.readReleaseLogs(lookup, query, current.target.Version)
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	if err != nil {
		detail := strings.TrimPrefix(err.Error(), "telemetry: ")
		return &releaseLogs{State: "unavailable", Detail: detail}, nil
	}

	logs.State = "observed"
	return &logs, nil
}

func (c *Command) readReleaseLogs(ctx context.Context, query *v1.ListLogsRequest, version string) (releaseLogs, error) {
	var logs releaseLogs
	examples := logExamples{seen: make(map[string]bool)}
	for {
		page, err := c.telemetry.ListLogs(ctx, query)
		if err != nil {
			return releaseLogs{}, err
		}
		logs.Incomplete = logs.Incomplete || page.GetEffectiveStartTime() != nil
		logs.collect(page.GetLogs(), version, &examples)

		if strings.IsEmpty(page.GetNextPageToken()) {
			logs.Examples = examples.lines.String()
			return logs, nil
		}
		query.PageToken = page.GetNextPageToken()
	}
}

type releaseLogs struct {
	// State records whether the log lookup was completed, skipped, unavailable, or discarded.
	State string
	// Detail explains an unavailable lookup in the PR reply.
	Detail string
	// Examples contains distinct quoted log lines retained for the AI prompt.
	Examples string
	// Omitted counts duplicate messages and those that did not fit.
	Omitted int
	// Errors counts error records matching the service and version in the queried window.
	Errors int
	// Incomplete reports coverage shortened by Einblick retention.
	Incomplete bool
}

func (logs *releaseLogs) collect(records []*v1.Log, version string, examples *logExamples) {
	for _, log := range records {
		if logAttribute(log.GetResource().GetResource().GetAttributes(), "service.version") != version {
			continue
		}
		logs.Errors++
		message := logMessage(log.GetRecord())
		if !strings.IsEmpty(message) && !examples.add(log.GetEventTime().AsTime(), message) {
			logs.Omitted++
		}
	}
}

type logExamples struct {
	seen  map[string]bool
	lines strings.Builder
}

func (e *logExamples) add(at time.Time, message string) bool {
	remaining := maxLogExampleBytes - e.lines.Len()
	if len(message) > remaining || e.seen[message] {
		return false
	}

	line := fmt.Sprintf("log [%s]: %q\n", formatTimestamp(at), message)
	if len(line) > remaining {
		return false
	}

	e.seen[message] = true
	e.lines.WriteString(line)
	return true
}

func rolloutWindow(update pulumi.Update, mergedAt time.Time) (time.Time, time.Time) {
	now := time.Now()
	hasTimestamps := !update.StartedAt.IsZero() && !update.CompletedAt.IsZero()
	isAfterMerge := !update.StartedAt.Before(mergedAt)
	if !hasTimestamps || !isAfterMerge || update.CompletedAt.After(now) {
		return time.Time{}, time.Time{}
	}

	start := update.StartedAt
	end := update.CompletedAt.Add(telemetryLookahead.Duration())
	if now.Before(end) {
		end = now
	}
	return start, end
}

func logAttribute(attributes []*common.KeyValue, key string) string {
	var match *common.KeyValue
	for _, attr := range attributes {
		if attr.GetKey() != key {
			continue
		}
		if match != nil {
			return strings.Empty
		}
		match = attr
	}
	return match.GetValue().GetStringValue()
}

func logMessage(record *logs.LogRecord) string {
	detail := strings.TrimSpace(logAttribute(record.GetAttributes(), "error"))
	body := strings.TrimSpace(record.GetBody().GetStringValue())
	if strings.IsEmpty(detail) || strings.Contains(body, detail) {
		return body
	}
	if strings.IsEmpty(body) {
		return detail
	}
	return strings.Concat(body, ": ", detail)
}
