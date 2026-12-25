# 🔍 AI reviews

[← Back to README](../README.md)

## 🔍 Request all configured reviews

Post `/ab review` to request all enabled reviews. You can enable code, security, test, and [documentation reviews](#-ai-documentation-reviews) independently in the [review configuration](configuration.md#-code-review-settings). The command needs no extra setting or job. If you enable no reviews, the worker declines the request.

With the **Pull request** [webhook subscription](configuration.md#-comment-webhooks),
the App posts a guide to the review commands when an account with current write
or admin access marks a draft ready. This includes CI accounts with that access.
The guide describes each review type and where to find the completed review.
The comment applies to PRs with both branches in the repository. Abgleich's
built-in command handler requires a human author. Redelivery can post the App
comment again.

The original unedited human comment authorizes source sharing for every enabled
review. The command checks current consent and PR eligibility once for all features
within the webhook deadline. Each workflow independently rechecks current
write/admin permission, PR eligibility, consent, and head/base revisions before
source access and publication, using the safeguards below. Review requests remain available with `hold` and
without auto-merge opt-in; forks are rejected.

Each feature retains its own model, queue, schedule, verdict, and native review.
If any requested review is queued or running for this PR, the worker declines
the whole new command and names a busy review in a PR comment. Wait for that
review to finish, then post the command again. This also applies after a push.
An individual command checks only its own review type. For example, you can
request a code review while a security review runs on the same PR.
Redelivering the original comment on the same revisions reuses its pending work.

During fix verification, `/ab review` reuses completed feature results and verifies each
feature's remaining blockers. Reissuing it on a later commit reuses that
verification. To request a fresh audit after verification has finished, use the
individual review command on new head or base revisions.
Acceptance feedback requires every review to be queued or already complete.
If one queue is full with other PRs, the command returns HTTP 503 and keeps
work accepted by the other features. Reissue `/ab review` after they finish
to request the remaining reviews. It reuses completed results requested through
`/ab review code`, `/ab review security`, `/ab review test`, or `/ab review doc`. Individual commands also reuse results
from `/ab review`. [Restart and failure recovery](operations.md#-code-review-recovery)
still applies per feature. Summaries are requested separately with `/ab summarise`.

## 🔬 AI code reviews

With [code reviews configured](configuration.md#-code-review-settings), post `/ab review code` to
request a review of an open, non-draft PR with both branches in the target
repository. Fork requests are rejected without AI inference.
A new, unedited human comment from a current writer or administrator authorizes
sharing PR metadata, patches, and requested files with OpenAI, including
private source in the reviewed repository. Submodule
source access is limited to public targets described under
[source access](configuration.md#-review-source-access).
No topic, auto-merge setting, label, or removal of `hold` is needed.
Approve provider data handling and billing before enabling reviews.

The independent `code` job processes at most four queued requests serially;
a full queue returns HTTP 503. Accepted requests wake the job immediately.
Requests from other PRs can wait in the queue. These queue runs process only
manual requests; repository-wide thread maintenance retains its configured interval.
After a transient provider failure, the job retries the affected review once using
the original comment and revisions. A failure comment asks for a new command if
recovery still needs a maintainer. See [review recovery](operations.md#-code-review-recovery).

Each review reserves half the remaining job time for final checks and publication. With the default settings, the model has at most one minute for code, security and test reviews and two minutes for [documentation reviews](configuration.md#-documentation-review-settings). Increase the feature’s `timeout` for deeper reviews. Individual HTTP requests have separate timeouts.

The worker gives the model read-only tools without GitHub credentials and instructs it to treat source as untrusted data. Each attempt uses one conversation bounded by its deadline, with no response storage or review-specific output-token cap.

All reviews start with every available patch. Reviewers
check repetitive edits for exceptions before grouping equivalent changes.
They trace distinct behavior changes from a supported caller to the outcome,
requesting complete files when the patch omits relevant code. For intentional
breaking changes, they check whether the documented migration works. They
also check boundary cases and alternate paths before concluding the review.
This saves space on large PRs but can add provider calls. Large patches or
tool results can still exceed provider context limits or worker deadlines.
Reviews focus on the PR's changes and related source in the reviewed repository,
with verified Go modules, Ruby gems, and Go language references available through the
[source tools](configuration.md#-review-source-access). Those tools also inspect
permitted direct submodules at their pinned commits. Reviews do not browse arbitrary
GitHub repositories; missing implementations outside those tools do not prevent completion.
The code-review prompt requires input and state handling findings to trace a
supported triggering path through producers and callers, accounting for upstream
generation and validation. Hypothetical inputs outside those preconditions alone
do not justify findings unless an explicit contract or trust boundary requires
handling them. The reviewer must challenge candidates against inspected evidence
that they are not bugs and describe the surviving trigger and prerequisites.

Each review combines shared evidence/result rules with its feature-specific
focus. The worker selects separate Go, Ruby, and Cucumber providers from the reviewed
repository's file tree and changed paths, including deletions. Mixed repositories
receive every applicable guide and source tool; unrelated language support is
omitted. These guides ship with the worker;
repository skills are never loaded as instructions. Ruby guidance follows
manifests and supported versions; Cucumber guidance traces scenarios through
steps, support hooks, configuration, and assertions.
These are static source reviews: running tests, rendering Helm manifests,
deploying, and inspecting live services are outside their scope. Lack of execution
alone does not make a review unfinished; material unresolved source gaps still do.

The App submits one native review with an overview and a separate inline
conversation for each new blocking finding that can be placed on the supplied
diff. **Blocking findings** appears below the decision when changes are requested.
It lists inline findings with their file and line, shows the full findings without
reliable diff placement, and links still-open findings to their original reviews.
Expand **Low-severity findings (P3)** for findings that do not block approval on
their own. Each full finding has a short
🐛 title with explicit severity (`P0` critical, `P1` high, `P2` medium, or `P3` low),
followed by separate
🔎 **Trigger**, 💥 **Impact**, and 🛠️ **Suggested fix** paragraphs. The worker
renders these labels and escapes each model-provided field. Security-review
triggers include attacker-controlled input and prerequisites. A review with no
supported findings still publishes its overview. Review prompts prioritize
concrete issues that matter to the current PR. The overview can briefly mention
a concrete risk that belongs to separate work when it helps the maintainer
make a decision. Reviews check trade-offs and verification limits acknowledged
in the PR description against inspected source and repository requirements. The
overview can credit reported validation and explain an accepted limit and its
remaining risk. Independently supported defects and unmet requirements remain
findings even when the description acknowledges them.
The worker selects the verdict from the structured result:

| Assessment | GitHub verdict |
| --- | --- |
| Any blocking finding, including one shown only in the overview | `REQUEST_CHANGES` |
| No blocking findings, with model-reported completion, earlier blockers accounted for, and no missing text patches or unavailable repository source | `APPROVE` |
| No blocking findings, with incomplete investigation, unverified earlier blockers, or missing required context | `COMMENT` (approval withheld) |

P0, P1, and P2 findings block in a full review. In a focused follow-up,
earlier blockers and new P0 or P1 findings can request changes. New P2
findings are advisory. P0 and P1 require inspected evidence for both the
trigger and the severe consequence.

The model assigns severity from the consequence of a supported trigger. P3
covers localized defects worth correcting in the current PR. P2 covers material
failures of supported behavior and gaps that meet the blocking criteria for [test reviews](#-ai-test-reviews) or [documentation reviews](#-ai-documentation-reviews). Standalone regression-coverage gaps belong to test
review. If missing evidence could move a finding across this boundary, the
prompt tells the model to report the review as incomplete.

The overview shows the worker's assessment and decision separately from model
prose, with ✅ for approval, ❗ for requested changes, and ⚠️ for comments.
**Review unfinished** means the model reports an incomplete investigation or
earlier blockers remain unverified. **Review completed with limitations** means the model reports
completion but missing patches or unavailable repository source limit the assessment. A
**Limitations** list identifies each missing patch and unavailable repository source. Both
outcomes withhold approval, carry no successful-result marker, and allow a new
manual request on the same revisions. Blocking findings still request changes
after an incomplete investigation, and a new request can retry that
review on the same revisions. Model completion is a self-report.
**External source notes** disclose unavailable dependencies and language references
separately. These gaps alone do not prevent approval when the reviewer has high
confidence in the changed repository code. Material unresolved questions still
require an incomplete assessment.
Confirmed binary files are outside the text review scope. **Excluded binary files**
lists them separately; their omitted contents and patches do not prevent approval.
When GitHub omits a patch, the worker requires explicit zeros for additions,
deletions, and changes before it can treat the text diff as empty. It verifies
that an added file is empty at the head or a deleted file is empty at the base.
For modifications and renames, the verified text must have the same regular-file
blob ID at the reviewed base and head, using the previous path for renames.
Otherwise the missing text patch prevents approval.
Every body contains escaped model text, with links and mentions inactive.
Dollar signs remain literal text rather than starting mathematical expressions.
Indented model examples remain plain text instead of forming Markdown code blocks.
Review text is published without credential redaction.
Details identify the request, head/base SHAs, model, and actual token
usage, or unavailable usage; no dollar costs are estimated. Missing patches are
disclosed, along with unavailable reads. **Inspected source** lists text
supplied through lookups. A file checked by the worker and reviewed only
through its patch does not appear in that list.
Citations are not verified, and code/tests are not executed. Findings may be incorrect
or incomplete. An approval indicates the review reported no blocking findings in
its stated scope.
Reviews never label, merge, or rebase. Open inline
conversations can block merging when the repository requires conversation
resolution. A review targets the analyzed head; a push after the final check can
still make it outdated. Evaluate approved data before
[broad use](development.md#-code-review-evaluation).

All review features share one GitHub reviewer identity. Final verdict checks
and publication are serialized within the worker process. An approval-eligible
review publishes a comment while any other feature's latest decisive App assessment
still requests changes, including across new revisions and restarts or after that
feature is disabled. Each feature's history is evaluated independently. A
complete assessment that meets the severity and context requirements for
approval or an explicit human dismissal clears that feature's request for
changes. Feature identities come from authenticated App result
markers, so adding a review requires no verdict allowlist. Commands keep independent
inference and queues. This does not require every review to run before the first approval.

GitHub's [review and branch rules](https://docs.github.com/en/pull-requests/how-tos/review-pull-requests/reviewing-proposed-changes-in-a-pull-request)
determine whether a request for changes blocks merging and whether an App approval
satisfies review requirements. Require CI and human/code-owner reviews separately
where needed, and enable stale-approval dismissal for changed commits. There is no
atomic review-state guard: another instance or review after the final read can race
publication. After the [command upgrade](configuration.md#-upgrade-review-commands-and-configuration),
existing GitHub verdicts still apply. The worker only reuses results saved under
the current feature names, so a new request can trigger another assessment of
the same revisions.

Authorization, comment identity, PR eligibility, and both branch identities and
revisions are rechecked before submission and publication. Changes discard stale
results and require a new request; already transmitted source cannot be recalled.
Before publication, the worker also checks that the latest authenticated
assessment for the same feature still matches the history used for inference.
A matching successful App result prevents another model call across restarts
when it is still the latest assessment for that feature, unless a maintainer
has since dismissed one of its inline blockers. Restoring an older revision
permits a new review when a newer assessment superseded its result.

## 🔁 Follow-up reviews

Reissue the same review command after pushing fixes. When the latest
authenticated result for a feature has open blockers, Abgleich verifies those
blockers against the current head and base and checks the behavior affected by
the fixes. A completed verification publishes **Fixes verified** with its
scope. A new P2 appears as advice without opening an inline thread or adding
to the saved blocker record.

To dismiss a single inline blocker, react with 👎 on its original Abgleich
comment and request the same review again. On the same revisions, the command
queues the check for saved blockers. The review job reads the reactions and
checks each reactor's current write access. If no dismissal qualifies, the job
keeps the existing result without calling the model. Otherwise the follow-up
skips the dismissed blockers. When every blocker was dismissed,
a completed verification reports **Blockers dismissed**. A later `/ab review`
reuses that verification. Withdrawing a dismissal while verification is running
can stop publication of the result. GitHub's **Resolve conversation** button
controls whether the thread itself is open.

Consent for the review command covers sharing eligible saved finding text and
current PR source with the provider. Follow-ups can look up regular files at
the reviewed base and head, including when a fix changes only the head.

A compact record in the native review body preserves blocker identities and
digests across restarts. Older records remain usable. The worker reads intact
finding text from the original authenticated review. Edited, removed, or
unavailable finding text leaves the blocker unverified and withholds approval.
The worker verifies the saved text again before sending it, then refreshes
consent and PR revisions before it contacts the provider.

Incomplete requests for changes preserve unresolved earlier blockers and allow
a retry on the same revisions. A missing blocker record leaves the earlier
request active and stops verification. A maintainer can inspect and dismiss
that review if appropriate before requesting a fresh assessment. A dismissal
ends carry-forward for that feature. If App authorship cannot be verified, the
review stops. Each review feature has its own history.
See [review recovery](operations.md#-code-review-recovery).

If an accepted review's PR merges, closes, or becomes a draft, the next processing
recheck attempts a cancellation comment linking to the original request, provided
the comment remains authorized and the job has time left. This applies while
queued and after generation starts; a request canceled before generation sends
no source to the provider.
An in-flight provider request may finish before cancellation is observed, but its
findings are discarded. Cancellation comments carry no successful-result marker.

After draining its queue, each scheduled review run uses its remaining deadline to
resolve its own App-authored inline threads that GitHub marks outdated on open
PRs with both branches in the repository, including drafts. Fork PRs receive no
thread maintenance. A repository listing or PR interrupted after earlier work
gets the first turn in the next scheduled run. If the first listing consumes
the deadline, the next repository goes first. If the first PR consumes it, the
next PR or repository goes first. Each review feature keeps its own position in
memory and reads fresh GitHub data. If the saved PR closes, maintenance visits
the other repositories before returning to that repository's open PRs. A
restart restores discovery order.
Current threads stay open. Replies do not prevent resolution
of an outdated App thread. This needs no new command or inference and
does not depend on topics, `hold`, auto-merge settings, or the original requester's
continued permission. Outdated means the comment's location became stale; it does
not establish that the issue was fixed. A fresh AI review still requires the
corresponding `/ab` command. GitHub provides no expected-state guard for thread
resolution, so changes after the final state and ownership check can race it.

## 🛡️ AI security reviews

With [security reviews configured](configuration.md#-security-review-settings), post `/ab review security`
to request a focused security review, including in private repositories. Both
branches must belong to the target repository; fork requests are rejected without
AI inference. A new, unedited human comment from a current writer or administrator
consents to sharing PR metadata, patches, and requested files with OpenAI.
Approve provider data handling and billing before enabling it. The PR must be open
and non-draft; topics, labels, `hold`, and auto-merge settings do not gate review.

The security prompt asks for bugs introduced or materially worsened by the change,
with attacker-controlled input, prerequisites, impact, and practical mitigation
supported by the diff and inspected source. It maps the attacker, execution
identity and authority, protected resource, and unauthorized result for changed
trust boundaries. Relevant checks follow callers, removed guards, failure paths,
queued work, caches, and authorization changes. CI and release changes receive
checks for privileged execution and artifact handoffs; AI integrations receive
checks for tool authority, context isolation, and output handling; availability
checks require an input-to-cost path and shared impact after accounting for
existing bounds. These checks are selected from the changed behavior and its callers.

For a known risk, the reviewer checks what changed in reachability and impact,
which boundary owns mitigation, and whether a documented deferral covers the new
path. Risks within that scope can appear as advisory follow-ups. A new security
consequence, exposure beyond that scope, or a security guarantee broken by the PR
can still warrant a finding.

The reviewer challenges both suspected findings and assumed protections. Missing
tests, a risky-looking API, malicious prompt text, or an absent secondary defense
alone does not establish a vulnerability or increase severity. The overview
describes the inspected security scope and identifies exact unresolved facts and
the evidence needed to resolve them. Material unresolved questions make the
assessment incomplete. Blocking findings still request changes.
The security review excludes speculation and unrelated existing issues.
All review commands use the [shared source lookup](configuration.md#-review-source-access).
Missing patches and unavailable source are disclosed; citations are not verified
and code/tests are not executed. A reply
with no supported findings does not certify security or constitute a complete audit.
Evaluate real examples before [broad use](development.md#-security-review-evaluation).

The independent `security` job uses its own bounded queue and releases the webhook
slot before inference. It publishes the same native overview and inline
conversations described for [code reviews](#-ai-code-reviews), and follows their
safeguards for source handling, inference budgets, escaped replies, token usage,
and consent/branch rechecks. It uses the same source-lookup conversation bounded by its deadline,
without response storage, fallback, or a review-specific output-token cap. It uses the same
[verdict rules](#-ai-code-reviews) and never labels,
merges, rebases, or executes code. Successful results are identified separately
from summaries and other reviews for each PR head/base pair; these tasks can run
for the same revision. See [security-review recovery](operations.md#-security-review-recovery).

## 🧪 AI test reviews

With [test reviews configured](configuration.md#-test-review-settings), post
`/ab review test` to assess whether a PR's tests protect changed behavior.
`/ab review` includes it when enabled. A new, unedited human comment from a current
writer or administrator consents to sharing PR metadata, patches, and requested
files, including private source, with the selected
AI provider. The PR must be open and non-draft with both branches in the target
repository; forks are rejected. Topics, labels, `hold`, and auto-merge settings do
not gate review.

The reviewer inspects changed tests and concrete coverage gaps for changed
production behavior. It traces the real caller-facing behavior through the
repository's existing harness, fixtures, helpers, hooks, and assertions. It checks
assertions, fixtures, determinism, and isolation where they affect the
reliability of checks for changed behavior. It searches nearby coverage before
claiming a gap. A blocking finding needs a supported failure path and a reason
to address it before merge. This includes a test suite that can pass for
a known material defect, lost protection for a material contract, a materially
broken test run, or a critical safeguard with a concrete high-impact failure
path and no credible check. The overview can note other concrete risks, and
routine coverage suggestions are omitted.

The reviewer groups blockers by the regression or safeguard they concern and
applies the same criteria on follow-ups.
When an earlier fix still misses the original failure path, the review explains
why the earlier finding remains open.

Missing-test findings identify an established test layer that can exercise the
regression or cite a PR requirement for automated coverage at a new layer.
Gaps that require new test infrastructure, such as a browser runner for an
HTTP-only suite, can appear in the overview when they help assess a concrete
remaining risk. Reported manual checks can provide validation evidence for the
reviewed change. The reviewer assesses any remaining automation gap against
the blocking criteria.

Correct library registration and direct configuration forwarding do not require
dedicated tests merely because removing that wiring would leave existing tests
green. Integration findings must identify meaningful repository-owned decisions,
transformations, validation, error handling, or compatibility behavior beyond
correct library use. The reviewer must establish a supported failure path before
requesting fault injection and must not demand new production seams solely to
force dependency failures in otherwise correct wiring.

The prompt asks the reviewer to inspect the repository root `.gocov` at the
reviewed head and treat matching code as deliberately excluded from required test
coverage, including exclusions added by the PR. It must not request additional
tests for that code or suggest removing or narrowing exclusions to require tests.
Patterns follow the repository's coverage tooling semantics. Excluded source stays
available as context, and weaknesses in changed existing tests remain in scope.
The overview describes applicable exclusions; they do not by themselves make the
assessment incomplete. This policy applies only to test reviews.

These are static source assessments. Tests and mutation tests are not run,
coverage is not measured, and suspected flakiness is not reproduced. Findings
explain the behavior at risk, how existing tests could miss it, and the smallest
useful correction through the established test boundary. Pure style preferences
and unrelated production bugs or build/CI workflow improvements are excluded.

The independent `test` job uses the same [shared review safeguards and verdict
rules](#-ai-code-reviews), including source tools, consent/revision rechecks,
inference budgets, safe native reviews, actual token usage, and outdated-thread
maintenance. Its queue and revision-specific `test` result markers remain
independent of other reviews. See [recovery](operations.md#-test-review-recovery)
and [evaluation guidance](development.md#-test-review-evaluation).

## 📖 AI documentation reviews

Post `/ab review doc` to check whether someone can follow the documentation to use or upgrade the changed feature. Once [configured](configuration.md#-documentation-review-settings), it also runs as part of `/ab review`.

A new, unedited comment from a writer or administrator authorizes sharing PR metadata, patches and requested files, including private source, with the selected provider. The [shared review safeguards](#-ai-code-reviews) apply. The PR must be open, ready for review and have both branches in the same repository.

The reviewer checks changed guidance and looks for existing docs that a code change may have made inaccurate. It follows a reader's task from the README, command help or API reference through examples, configuration and migration instructions. It can inspect callers in the available source. It cannot search unrelated client repositories or run examples.

The reviewer looks for clear language and examples that follow the conventions of the language or framework. It may suggest a diagram if readers would struggle to follow a sequence of steps. Essential instructions should also be available in text.

For example, if a library changes how callers release a connection, the reviewer can check the quickstart and API comments for the new cleanup step. It can request changes if following the example would exhaust the connection pool. A confusing heading that hides the right example may warrant a low-severity finding. Wording preferences and harmless line wrapping alone do not warrant findings.

The `doc` job publishes its own GitHub review. Use `/ab status` to check progress. For interrupted requests, see [documentation review recovery](operations.md#-documentation-review-recovery).
