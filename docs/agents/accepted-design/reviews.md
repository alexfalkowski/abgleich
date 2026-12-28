# Accepted design for AI reviews

Part of the [accepted-design index](../accepted-design.md).

## Per-feature requests and consent

Keep `/ab review code`, `/ab review security`, `/ab review test`, and `/ab review doc` optional under `review.code`, `review.security`, `review.test`, and `review.doc`. Each uses the shared workflow with its own queue and job. Require a fresh, unedited human comment, current write or admin permission, and an open, non-draft PR with both branches in the repository. Eligibility is independent of topics, `hold`, and auto-merge settings.

Authorize review deliveries independently. Share two webhook delivery slots across all review commands and return HTTP 503 before calling GitHub when both are occupied. Keep the serial commands' delivery slots independent. Bound accepted work in each feature's queue and keep inference independent of the webhook.

`/ab review` requests every enabled review constructed by `workflow.Factory`. Keep the original aggregate comment as consent at every recheck. If a requested feature is queued or running for the same PR, decline a new command in full, even after a revision change. Name a busy feature on the PR and ask the maintainer to retry after it finishes. Redelivery of the original comment on the same revisions can reuse its pending work. Check and enqueue the requested features atomically with respect to competing deliveries. Independent review types and other PRs can still queue work. Keep completed results reusable across commands. If a feature fails or its queue is full with other PRs, retain work accepted by the other features. Overall acceptance requires at least one enabled feature and acceptance by every requested feature.

Post a guide to the review commands when an account with current write or admin access, including a CI account, marks a same-repository draft ready. The PR dispatcher routes the verified GitHub event to the registered comment handler. The handler checks the sender's permission and posts through `github.Service` within the webhook deadline. Human comment authorization governs review requests.

[Review factory](../../../internal/review/internal/workflow/factory.go) · [Authorization scenarios](../../../test/features/review/authorization.feature) · [Aggregate scenarios](../../../test/features/review/factory.feature)

## Inference boundaries

Recheck current authorization, PR eligibility, and both branch identities and revisions before source submission, each source tool lookup, each provider request, and publication. Discard stale results.

Each attempt uses one conversation without response storage, fallback, execution tools, or a review-specific output-token cap. The conversation receives half the remaining feature job budget. Individual HTTP requests make one attempt and retain their own deadlines.

Retry a failed review once for transient provider or connection failures. Keep the original comment, head, and base in the feature's bounded queue while other ready work can continue. Use a fresh job budget and repeat existing consent, revision, and result checks before running another conversation. Add about one second of jittered backoff to any provider `Retry-After` within the one-minute limit. Report terminal failures once. Quota exhaustion, expired conversation or job budgets, rejected requests, and ambiguous publication do not trigger a retry.

Report the request, head and base SHAs, model, and actual provider token usage. Any missing usage makes the total unavailable. Keep billing credentials and dollar estimates outside the workflow.

[Inference](../../../internal/review/internal/workflow/inference.go) · [Inference scenarios](../../../test/features/review/inference.feature) · [Review source boundaries](review-sources.md) · [Review guide](../../reviews.md)

## Linked issues

Use the final `Closes #N` or `Refs #N` footer before optional AI attribution to read one same-repository issue through `github.Service`. Share only its title and body as untrusted context. Check claimed resolution for `Closes` and limit `Refs` to the PR's stated scope. Leave evidence thresholds, follow-up scope and revision-based result reuse unchanged. Disclose unavailable issues through the existing best-effort source notes.

Capture the issue reference from the signed comment event. Require the same keyword and issue number at admission and when each queued attempt starts. Omit the issue on a mismatch. Stop before submitting prepared issue text if the selection has changed. Limit the optional lookup to half the remaining job time and keep the GitHub request timeout in force.

[Issue lookup](../../../internal/review/internal/sources/issue.go) · [Review context](../../../internal/review/internal/workflow/context.go) · [Context scenarios](../../../test/features/review/context.feature) · [Linked issues](../../reviews.md#-linked-issues)

## Verdicts and publication

Use the [shared review rules](../../../internal/review/internal/workflow/prompts/common.txt) to check explicit intent, trade-offs and verification limits in the PR description against inspected behavior and repository requirements. Omit objections to a choice that the change implements within those requirements. For an overlapping finding, explain the independent defect or unmet requirement that remains even if the choice is accepted. Require supporting repository evidence for claimed deferrals. Credit reported validation and explain a nonblocking residual risk in the overview only when it helps the maintainer decide.

Evaluate a security finding against the reviewed repository's documented authority and trust boundaries. Require a supported path to a protected resource before assigning P0 or P1. An owner-accepted risk applies within its documented scope.

Decode a structured result with an overview, a completion boolean, and findings with prose bodies and optional path, line, and diff side. P0 through P2 findings request changes in full assessments. During fix verification, authenticated earlier blockers and new P0 or P1 findings can request changes. New P2 findings appear as advisories. Approval requires a complete assessment, earlier blockers accounted for, and all required text patches and repository source available. Otherwise publish a comment without a success marker so a new request can retry.

Test review owns standalone regression-coverage gaps. It requests changes for a missed known material regression, weakened protection for a material contract, a material failure of the test run, or an unverified critical safeguard with a concrete high-impact failure path. Use the overview for other concrete risks and omit routine coverage suggestions. Apply the same criteria to earlier blockers and newly discovered gaps.

[Documentation review](../../../internal/review/doc/prompt.txt) owns changed guidance and documentation affected by changes to a supported task. Check the reader's path against inspected callers and the public contract. Keep the review independent so operators can choose its model and cost. Keep language guidance in the source providers and respect the [existing source boundaries](review-sources.md).

Reserve documentation blockers for material consequences. Require each P3 to show a specific, recoverable mistake or difficulty completing a step. Group problems with the same cause and fix. This keeps distinct obstacles visible without a numerical cap. Omit optional improvements from findings and the overview. Revisit the threshold if [model evaluation](../../development.md#-documentation-review-evaluation) shows missed obstacles or persistent unnecessary suggestions.

Publish one native review pinned to the reviewed head. Open a separate inline conversation for each new blocker that can be placed on the fetched patch. List inline blockers below the decision alongside findings without valid placement and still-open findings linked to their original reviews. Put P3 findings in an expandable section. Escape model text and deactivate links and mentions in every body.

Assessment owns verdict policy and `github` validates API events. All review features share one GitHub reviewer identity, so serialize their final checks and publication within the worker process. Withhold approval while another feature's authenticated request for changes stands, even after a new revision, restart, or feature disablement. A later assessment that meets the severity and context requirements for approval or a human dismissal clears that feature's request for changes. Incomplete assessments leave blockers in place. Discover feature identities from authenticated result markers without a verdict allowlist.

GitHub repository rules enforce merge requirements. Reviews never request merge automation. GitHub has no atomic review-state guard, so another instance or review can race publication after the final read.

[Assessment](../../../internal/review/internal/assessment/doc.go) · [Final publication](../../../internal/review/internal/workflow/publication.go) · [Verdict scenarios](../../../test/features/review/verdict.feature) · [Publication scenarios](../../../test/features/review/publication.feature)

## Result history and follow-ups

Deduplicate successful App results using worker-generated markers keyed by feature, case-insensitive target repository, PR identity, head, and base. Read complete discussion and native review history and require API-authenticated App attribution. Source-enabled reviews use v2 markers so patch-only results do not suppress them. New revisions allow new requests. Re-review also remains possible when a newer assessment supersedes the result for a restored revision. Summaries keep independent history.

Use `code`, `security`, `test`, and `doc` as the review job names, AI generation task names, and result namespaces. Reuse, follow-up evidence, and thread ownership require the current feature namespace. Generic approval checks still honor authenticated requests for changes under earlier namespaces. See the [upgrade instructions](../../configuration.md#-upgrade-review-commands-and-configuration).

Carry earlier blockers from the latest authenticated same-feature assessment when it has a usable follow-up record. Verify the saved blockers against the current head and base, including behavior affected by the fixes. Record successful verification as Fixes verified. A missing blocker record leaves the earlier request active. A dismissal ends carry-forward. Incomplete requests preserve unresolved blockers and can be retried on the same revisions.

An authorized 👎 on the original inline finding dismisses that blocker from follow-up evidence and carry-forward. Require current repository write access and recheck the dismissal before inference and publication. For a matching request for changes with saved blockers, queue the same-revision check for both individual and aggregate commands. Read original finding comments, reactions, and reactor permissions in the job. Reuse the existing result without inference if no dismissal qualifies. Keep the verification scope when all saved blockers were dismissed and record a completed verification as Blockers dismissed for aggregate reuse.

During a verification cycle, reuse completed feature assessments for aggregate requests, including later revisions after the fixes are verified. An individual request can audit a new revision after its own earlier blockers clear. Keep the existing revision-specific reuse of results and the shared publication gate. Recheck App history and saved finding text before provider submission, then refresh requester consent and PR revisions after reading the saved findings. Failures carry no success marker. After ambiguous publication, a later human request checks existing results before generating another review.

[Authenticated assessment history](../../../internal/review/internal/history/assessment.go) · [Follow-up scenarios](../../../test/features/review/followup.feature)

## Outdated threads

After draining its manual queue, each scheduled review run spends its remaining deadline on its own App-rooted inline threads. Queue-triggered runs process manual requests only. Maintenance covers open PRs, including drafts, with both branches in the repository. It is independent of auto-merge, `hold`, topics, and original requester consent.

Complete repository discovery and each PR's thread pagination before attempting resolutions. After a deadline, give a repository listing or PR interrupted late in the run a full turn. Advance past a listing or PR that used the first turn. If the saved PR closes, visit the other repositories before revisiting its open siblings. Wrap through fresh results and keep each feature's position in memory. Refresh both branch repositories, PR and thread identity, ownership, and state before each resolution. Resolve only unresolved threads GitHub marks outdated and the viewer can resolve. Authenticate the root and parent review and match the feature's result namespace. Preserve queue and maintenance failures and continue other candidates after an individual failure. After a failed or ambiguous mutation, later scheduled runs rediscover current state.

Outdated placement alone gives no evidence that the finding was fixed. Keep current threads open and inference manual. Maintenance uses the existing feature job and configuration, with scheduled discovery and no persistent worker state. GitHub has no expected-state guard for resolution, so changes after the final read can race the mutation.

[Thread reconciler](../../../internal/review/internal/threads/reconciler.go) · [Thread scenarios](../../../test/features/review/threads.feature)
