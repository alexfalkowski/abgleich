# 🛠️ Operations

[← Back to README](../README.md)

## 🩺 Health

| Endpoint | Behavior |
| --- | --- |
| `/abgleich/healthz` | Shared external connectivity check. |
| `/abgleich/readyz` | Process readiness, independent of scheduled job outcomes. |
| `/abgleich/livez` | Process liveness, independent of GitHub failures. |
| `/abgleich/metrics` | Prometheus metrics when that exporter is configured. |

Job failures, conflicts, authentication errors, and timeouts do not affect health.
Infraops probes private readiness and liveness directly, even without a Service
or Ingress.

## 📊 Telemetry

Each completed job logs `job` (`automerge`, `cleanup`, `summarise`, `code`, `security`, `test`, `doc`, or `diagnose release`), `duration`,
`interval`, `overrun`, and `trigger` (`schedule` or `queue`):

| Outcome | Log level | Details |
| --- | --- | --- |
| Success | `info` | The check completed within its interval. |
| Successful overrun | `warn` | The check succeeded but exceeded its interval. |
| Failure | `error` | Includes the error, even when the check also overran. |

Timeouts cancel active work. Overruns preserve the handler's outcome and set
`overrun: true`; subsequent scheduled starts while that job is still running
are skipped without queuing.
Auto-merge and cleanup continue after ordinary failures while the job has time
remaining. Job errors include repository and PR or branch identity where
available. GraphQL errors count even with HTTP 200.

When an accepted summary or review request fails, its `job finished` error
includes the repository, pull request number, original comment ID, and processing
stage. One job record can include failures for several requests. Use the request
identity to find the affected PR and check for a result before reissuing the command.

When GitHub reports an exhausted GraphQL quota during initial review source
collection, the job error includes `github: rate limit reached`. This also
applies when one batch uses the last available point and the client defers
the next batch until the quota resets. The source collection failure comment
directs maintainers to the worker logs.

Event checks log `automerge event finished` with `repository`, `duration`, and
an error on failure. These outcomes are separate from scheduled `job finished`
records. Event failures do not affect readiness or liveness and are not
automatically requeued; later events and scheduled sweeps reconcile fresh state.
An event check can succeed without a rebase while waiting for final CI evidence.

Each `job finished` or `automerge event finished` record summarizes the GitHub
HTTP calls made during that run. Calls made while handling a webhook appear
in the webhook's HTTP summary. A queued check gets its own summary when it
finishes. These summaries replace individual GitHub HTTP client logs.

Use `http.calls` to count calls and `http.duration` for their combined duration.
Concurrent calls can add up to more than the run's duration. `http.errors`
counts transport failures and HTTP responses with status 400 or higher.
Only observed fields appear. Check the outcome's `error` for application
failures such as GraphQL errors returned with HTTP 200.

With [tracing enabled](configuration.md#-trace-sampling), each scheduled or
queued job starts a trace named `job.<job>.<trigger>`. Each repository check
queued by a webhook starts its own `automerge.event` trace. Use the summary's
`trace_id` to find the run and its outbound HTTP spans in your trace backend.

Unsampled runs omit routine success summaries. Warnings, failures, summaries
with recorded HTTP errors, and explicit action logs still follow the configured
log level. An unsampled trace can have a log record without an exported trace.
Alert on repeated failures and overruns. Use missing completion logs to detect
missed runs only when every successful run is logged.

When GitHub reports a secondary rate limit via HTTP 403, HTTP 429, or an
HTTP 200 GraphQL error, the worker pauses installation requests. The same pause
applies when installation-token renewal returns HTTP 429 or HTTP 403 with
evidence of throttling. A valid `Retry-After` on a renewal 403 starts the
pause even if the response body stalls. The worker logs
`paused GitHub installation requests` with the effective `resume_at`,
`http_status`, `github_request_id`, `retry_after`, `rate_limit_remaining`, and
`rate_limit_reset` (Unix seconds). Missing or unrecognized header values have
empty fields. Each throttled response can extend the pause. Scheduled jobs and
webhooks that use the installation fail their installation API calls immediately
while the pause is active. Restarting the worker clears it.

To verify a cooldown, find the next `resumed GitHub installation requests`
record on the same worker instance. Its timestamp marks the first installation
request admitted after `resume_at`. The record identifies the HTTP method and
path. Check the job, event, or webhook summary for the overall outcome.
A circuit breaker can still reject an admitted request. App-authenticated
installation validation uses a separate request path and can run during the pause.
For repeated throttling, increase the [auto-merge interval](configuration.md#-auto-merge-schedule).
There are no custom job metrics; standard go-service HTTP and runtime exporters
remain available.

Accepted actions log `requested pull request rebase`, `enabled pull request auto-merge`,
or `merged pull request` with repository, PR, and branch. Before sending a guarded
deletion request, cleanup logs `attempting branch deletion` with the repository,
branch, and expected tip SHA. A confirmed deletion logs `deleted branch` with the
same fields. Retain the attempt records for recovery after a lost response.
`resolved pull request review thread` includes repository, PR, and thread identity without
comment contents.
`published pull request review` includes repository, PR, reviewed head SHA, and
the submitted `event` (`COMMENT`, `APPROVE`, or `REQUEST_CHANGES`).

Monitor `ai generation` for task (including `code`, `security`, `test`, and `doc`),
`provider` (connection name), `provider_kind` (adapter kind), model, duration,
and successful token usage.
`largest_tool` and `largest_tool_output_bytes` identify the largest successful tool
response's name and returned text size in bytes, including when later inference fails.
With no nonempty successful tool response, these are an empty name and zero bytes.
Success logs at info and failure at error. Provider failures add `http_status`,
`provider_code`, `provider_type`, `provider_request_id`, and `provider_turn` when available;
codes and types must be recognized, and request IDs must match the supported format.
Provider diagnostics exclude raw messages/responses, request bodies, URLs, source,
and credentials.

## 📦 Deployment

Run the standard service container as one long-lived active instance; scheduling
limits are per process, while head guards protect against concurrent updates.
Use liveness for restarts to avoid outage-driven restart loops. Shutdown cancels
all scheduled jobs, stops the automerge coordinator, then closes outbound
connection pools.

## 🧯 Recovery

### 🔄 Auto-merge recovery

No checkpoint or database is needed. After crashes, timeouts, or ambiguous
responses, the next sweep reconciles fresh GitHub state. An accepted update can
finish after the caller stops waiting; inspect remote state before acting manually.
Existing GitHub auto-merge on fork PRs is left unchanged; disable it in GitHub
separately if needed. Use a branch in the target repository for merge automation.
If event rebasing is waiting, inspect the configured completion signal on the
current head. Failed workflows that never emit their final signal and GitHub
permission failures when reading CI evidence leave repair to the scheduled sweep.

### 💬 Webhook recovery

GitHub does not automatically redeliver failures. Inspect the App delivery result
before redelivering after recovery. For a ready-for-review event, confirm that
the original repository name and PR number still identify the intended contribution.
Check its discussion and redeliver only if the App's review command guide is missing.

Scheduled sweeps recover automation state after missed, rejected, or lost
repository notifications by checking current state. Comment commands require
their own delivery. Ambiguous label responses are not automatically retried.

### 📝 Summary recovery

Pending requests are lost on restart; post `/ab summarise` again. For a fresh
summary, delete the existing App summary first. Failure replies permit retrying.
App comments are checked before generation and publication, including after
ambiguous responses. Inference can repeat if generation finishes without publication.

### 🩺 Release diagnosis recovery

Post a fresh `/ab diagnose release` after a restart loses pending work or to
check newer deployment evidence. Redelivery of a published request reuses its
App reply. Abgleich treats a failed deployment with a published diagnosis as
successfully handled. If evidence is missing, check the PR's merge commit for
the Pulumi and CircleCI results and verify the App's read permissions.

### 🔬 Code-review recovery

Abgleich retries a review once after a temporary provider rate limit, an
unavailable provider, or a transient connection failure. It uses the original
comment and revisions, and other ready reviews can proceed during the delay.
The retry starts with a fresh job deadline. Abgleich adds jittered backoff to
the provider's delay, accepting `Retry-After-Ms` or `Retry-After` in seconds
(including fractions) or as an HTTP date. A delay beyond one minute,
`X-Should-Retry: false`, quota exhaustion, a rejected request, or an expired
review budget stops automatic recovery. These headers apply even if the
response body stalls.

Post a new `/ab review code` after a restart loses pending work or a failure comment
asks for another request.
If the worker names a busy review on the PR, wait for it to finish before
posting the command again. Use `/ab review` to request all configured reviews
again. Each feature reuses its successful results and queues only missing work.
Failures, including malformed model result JSON or a missing or null `complete`
field, carry no successful-result marker and use ordinary failure comments. These
show an emoji summary, a safe reason, and recovery advice. Collapsed **Failure details**
identify the processing stage, original request, head/base SHAs, configured model,
unavailable token usage, and available provider diagnostics described under [Telemetry](#-telemetry).
They also show the provider turn and any positive provider delay when known.
After a successful retry, the published token total is unavailable because the
failed conversation has incomplete usage. The job log identifies failed retries.
Unknown provider metadata and raw provider messages are withheld from comments.
Before generation and publication,
the worker reads complete discussion and native review history for matching App
results; human or other-App lookalikes do not count. Deduplication includes task, case-insensitive
target repository, PR identity, head, and base. A matching result reuses its
original usage; new head or base revisions permit another manual review.
Submitted approvals, requests for changes, comments with success markers, and
dismissed results prevent duplicate inference. A maintainer can request
verification on the same revisions after [dismissing an inline blocker](reviews.md#-follow-up-reviews).
If the review job cannot determine whether a finding was dismissed, the job
logs the GitHub error. Reissue the command after GitHub recovers. Incomplete comments carry no
success marker; retry with a new command after addressing missing context or
increasing the relevant [review budget](configuration.md#-code-review-settings).
Existing ordinary App results remain valid and can still be deleted before a
fresh request. For an aggregate request during or after fix verification,
completed features are reused. An individual feature can perform a fresh review
on a new revision after its earlier blockers have cleared. Inference may repeat when
an earlier attempt generated without publishing. Ambiguous publication is never
automatically retried; a later human request first discovers any published result.
Inspect job and generation errors for incomplete API responses, provider failures,
context-size failures, and deadlines before retrying.

Outdated-thread maintenance rediscovers GitHub state on the existing review
schedule, including after restart or a lost resolution response. No human command
is needed for this cleanup. Queue work, job deadlines, or GitHub failures can delay
it; failed threads do not block other candidates. Closed PRs, fork PRs, and disabled
review features receive no maintenance. Existing overview comments and overview-only
findings remain historical output. See [review behavior](reviews.md#-ai-code-reviews).

### 🛡️ Security-review recovery

Post a new `/ab review security` after pending work is lost on restart or a failure
comment asks for another request. The [code-review recovery rules](#-code-review-recovery) also apply here:
complete discussion lookup, authenticated App results, revision-specific reuse,
and no automatic retry of ambiguous publication. Security results use their own
`security` marker, so other tasks do not suppress a security review.

### 🧪 Test-review recovery

Post a new `/ab review test` after pending work is lost on restart or a failure
comment asks for another request. Use `/ab review` to request remaining configured reviews. The
[code-review recovery rules](#-code-review-recovery) apply, with independent
`test` result markers. Outstanding requests for changes from disabled
features still apply when another feature considers approval. A later assessment
that meets the severity and context requirements for approval or a human
dismissal clears that feature's request for changes.

### 📖 Documentation review recovery

If a restart loses a pending request or a failure comment asks you to retry, post a new `/ab review doc`. Check the `doc` job and AI generation logs. The [shared recovery rules](#-code-review-recovery) apply. Disabling `review.doc` leaves earlier requests for changes in effect until the reviewer verifies a fix or a maintainer dismisses the review.

### 🧹 Cleanup recovery

Check the branch in GitHub first. If cleanup removed it, use the SHA from
`attempting branch deletion` to recreate the branch while GitHub retains the
commit. For a merged PR, you can also use **Restore branch**.
