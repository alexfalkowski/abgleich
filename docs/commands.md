# 💬 Comment commands

[← Back to README](../README.md)

## 💬 Comment requests

With [webhooks configured](configuration.md#-comment-webhooks), post a new PR comment containing
exactly `/ab help`, `/ab automerge`, `/ab status`, `/ab summarise`, `/ab review`,
`/ab review code`, `/ab review security`, `/ab review test`, `/ab review doc`, or `/ab diagnose release`. Commands are
case-sensitive and allow surrounding whitespace.
The worker ignores extra text, unknown commands, and bot-authored comments
before taking a delivery slot or adding reactions. Edited comments do not authorize
requests. Mention-based commands are unsupported. The worker re-reads the comment
and PR and checks the author's current write or admin permission. The App reacts
on the original comment:

| Reaction | Meaning |
| --- | --- |
| 👀 | The signed command was received and processing started. |
| 👍 | Abgleich accepted the command. Help or status was posted, auto-merge was requested or already enabled, or a summary, review, or diagnosis was queued or already present. |
| 😕 | The request was ineligible, rejected, or failed. |

Use `/ab help` to see every command and its safeguards in the PR conversation.
The guide includes the optional AI commands and explains when they are available.

Use [`/ab review`](reviews.md#-request-all-configured-reviews) to request every
configured review with one comment.
See [upgrade instructions](configuration.md#-upgrade-review-commands-and-configuration)
for the retired command names and the security settings migration.

`/ab automerge` adds the durable `automerge` label for the next automation check
when both branches belong to the repository. Fork requests are rejected, including
when already labeled or enabled for auto-merge. With PR event subscriptions
enabled, GitHub's label event prompts that check. Existing labels or enabled
auto-merge need no write, but
authorization is still checked. Acceptance does not mean merging has finished.

A command at or before a label removal or auto-merge disablement cannot restore
the label; missing history blocks action. After revocation, remove any remaining
label and post a later command. Checks survive restarts. Label writes lack an
expected-state guard, so concurrent manual changes can still race them.

Reactions are best effort; failures are logged. Receipt feedback gets at most
one second and a quarter of the remaining delivery budget; final feedback uses
the remainder. Redelivery reuses reactions and can leave both rejection and
acceptance feedback. Consult current PR state for the outcome.

## 🔎 Explain a pull request's automation status

`/ab status` explains what Abgleich would do, why, and what to do next.
The reply shows GitHub's current auto-merge state separately. For example,
`hold` pauses Abgleich while GitHub auto-merge can remain enabled.
When a PR needs explicit opt-in, the reply suggests `/ab automerge` or
the `automerge` label only if the repository allows squash merging.
Otherwise, it explains which setting an administrator needs to enable.

Expand **Status details** to see the applicable policy, head commit, UTC
assessment time, and link to the original request. If GitHub can't provide
the event history or branch comparison needed for a decision, the reply
explains what's missing and when to retry.

When this worker has outstanding [AI reviews](reviews.md) for the PR, the
**Reviews in progress** table links each review to its original request and
shows its stage and elapsed time since it entered the queue. Stages include
queued, collecting source files, analysing changes, waiting to retry, and
publishing the review. Elapsed time includes any retry delay.

The table is a snapshot. Post `/ab status` again to refresh it. A review can
still appear after a push until the worker rechecks the revisions. Completed
reviews disappear from subsequent snapshots. Queues are local to the worker
and are lost on restart.

Status is advisory and performs no merge automation. Consult GitHub's merge box
for individual failing checks or missing reviews. A detected revision or policy
change rejects the request without a reply (HTTP 409); post a new command to retry.
Reads are not atomic, and state can change after the final check. Publication
is never retried automatically; an ambiguous response or webhook redelivery can
leave duplicate replies.

## 🩺 Diagnose an Infraops release

After an application release PR merges to `master` in `alexfalkowski/infraops`,
post `/ab diagnose release` with current write or admin access. The worker must
have [release diagnosis enabled](configuration.md#-release-diagnosis-settings).
Abgleich compares the app manifest at the merge commit and its first parent.
If the change could refer to multiple versions or workloads, the reply explains
that the target could not be determined.

The reply reports the current `apps/prod` Pulumi update and CircleCI's `apps_update`
job status from the merge commit, with links when available. Abgleich uses the job
status only when GitHub identifies CircleCI as its creator. The AI assessment
uses the Pulumi outcome and version-matched Einblick errors to identify a next step.
A successful update leaves runtime health unverified.
Sparse evidence or an unavailable model still produces a reply with the
available facts. Post a new comment to check a later update.

Each request authorizes sharing the released service, version, and Pulumi
outcome with the configured AI provider. When Einblick is configured,
the provider also receives the matching error count, coverage, and up to 16 KiB
of distinct error examples. If the search fails, the reply marks telemetry as
unavailable and keeps the verified deployment facts.
PR readers can see the observed facts and the AI assessment.
The model is asked to paraphrase error messages. Raw check output and patches
stay out of AI requests and replies. Editing the comment or losing write access
can cancel processing.

## 💬 Webhook delivery

Webhooks require SHA-256 signatures and respect the configured body limit.
Ignored, queued, or completed deliveries return 204, invalid signatures 401,
unauthorized commands 403, and API failures, conflicts, or timeouts non-success responses.
A comment command can also return 403 or 429 when GitHub reports a secondary
rate limit. A command deferred by an active cooldown or by cached GitHub quota
returns 429. Check the [cooldown logs](operations.md#-telemetry) for the
secondary-limit deadline before retrying.
Repository notifications queue an automation check. A ready-for-review delivery
for a same-repository PR also waits for the App to verify the sender's write or
admin access and post a review command guide. A denied permission or GitHub
error can therefore return a non-success response after the check is queued.
Monitor event-check logs for the reconciliation outcome. Before redelivering a
ready event, confirm that its repository name and PR number still identify the
intended pull request.

Help, automerge, status, summary, and release diagnosis each have one delivery slot per process. An
overlapping delivery of the same command returns HTTP 503. Different commands
can run together, including on the same PR.
Help, automerge, and status finish within the request. Summaries and release diagnosis
queue in memory and run inference in the background.

All review commands share two webhook delivery slots per process. A
review delivery returns HTTP 503 before calling GitHub when both slots are in
use. Review deliveries check authorization independently and run inference in
the background. If a new command overlaps a review already queued or running
on this PR, it returns HTTP 503 and a PR comment asks the maintainer to retry.
For `/ab review`, one overlapping type declines the whole command. An individual
command checks only its own type. A full feature queue also returns HTTP 503.
Help, automerge, status, and summary retain their own delivery slots when both review
slots are in use.

Authenticated API requests run independently, so a slow background request does
not block command processing. Token acquisition is serialized, and the delivery
deadline also bounds waiting for token renewal. Polling continues without webhooks;
App API failures can block both. See [webhook recovery](operations.md#-webhook-recovery).
