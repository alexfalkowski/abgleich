# 🛠️ Development

[← Back to README](../README.md)

## 🗂️ Structure

The project follows the structure in [golang-standards/project-layout](https://github.com/golang-standards/project-layout).

## ✍️ Style

This project favours the [Uber Go Style Guide](https://github.com/uber-go/guide/blob/master/style.md)

## 🏁 Setup

After completing the [quickstart's bootstrap steps](../README.md#-bootstrap-and-build), run the auto-merge features:

```sh
make features feature=features/automerge
```

Use `make help` for commands and CI feature groups, such as `make features-dependabot` and `make features-summaries`. `make features-codereview`, `make features-secreview`, `make features-testreview` and `make features-docreview` select separate scenarios and example groups, including their cases in the shared `features/review` files. Cases exercising multiple review commands belong to one group so they run once across CI. CI runs named groups in separate jobs. For a smaller local run, use the same targets, such as `make features-codereview-followups`, `make features-codereview-threads`, `make features-secreview-results`, or `make features-reconciliation-events`. The broader targets, including `make features-codereview-results` and `make features-reconciliation`, run their full groups locally. Individual review features live in [`code`](../test/features/review/code), [`security`](../test/features/review/security), [`test`](../test/features/review/test), and [`doc`](../test/features/review/doc) under [`test/features/review`](../test/features/review). Feature-specific step definitions use the same folders under [`step_definitions/review`](../test/features/step_definitions/review). Shared review scenarios and steps live in their respective review parent directories and are grouped by domain. Steps used across features live under [`step_definitions/shared`](../test/features/step_definitions/shared).

Review feature files such as `authorization.feature`, `inspection.feature`, `manifest.feature`, and `verdict.feature` match the corresponding files in [`workflow`](../internal/review/internal/workflow). Run one domain from the repository root:

```sh
make features feature=features/review/authorization.feature
```

Run groups one at a time: the harness shares ports. Untagged features belong to the worker group; group definitions live in [Makefile](../Makefile). Keep `@manual` and `@startup` for Nonnative lifecycle hooks: `@manual` stops workers started by scenario steps, while `@startup` starts and stops the worker automatically.

The Ruby Cucumber/Nonnative harness runs the worker against independent fake GitHub REST/GraphQL and OpenAI APIs on one local listener, with accelerated schedules and disposable credentials. It never mutates real repositories or calls a live model. Keep committed fixtures in `test/secrets/` unchanged; failure scenarios select separate invalid or missing paths. Every existing and new Cucumber or benchmark scenario selects a complete, immutable checked-in YAML configuration from `test/.config/` through `Abgleich.use_config`. Steps never rewrite configuration files or generate runtime configurations; worker startup and restarts read the selected file directly. Logs and results go to `test/reports/`. Browse [features](../test/features) for behavior coverage and [CI](../.circleci/config.yml) for build and release workflows.

## 📦 Einblick log queries

The worker builds with checked-in Go types for Einblick's `ListLogs` RPC. To update them, set the Einblick module version in [`api/buf.gen.yaml`](../api/buf.gen.yaml) to the release label published in the Buf Schema Registry. Run these commands from the repository root.

```sh
make -C api generate
make dep
make features feature=features/diagnose/release.feature
```

Generation requires the Buf CLI and registry access. If [`service.pb.go`](../internal/diagnose/internal/einblick/v1/service.pb.go) changes, commit it with the version update.

## 🔬 Code-review evaluation

Fake-provider scenarios verify integration, not model accuracy. Before broad use, evaluate operator-approved PRs with known bugs and clean changes, recording useful findings, misses, false positives, latency, and token usage. Validate source selection as well as final answers: useful context must be found automatically. Live calls require separate authorization and never run in CI. Retain the complete inputs, lookup transcripts, raw answers, and grading notes so the results can be inspected and reproduced. Before relying on approvals, measure false approvals on known faulty changes, missed high-severity bugs, and false requests for changes on clean controls. When evaluating approval for P3-only reviews, include P3-only controls and count material findings undergraded as P3 against independently assigned grades. Include incomplete-context cases and caller/dependency bugs requiring automatic source discovery. Re-evaluate after model, prompt, or source-selection changes; fake-provider scenarios establish verdict integration only. Include a documented verification limit with a reported manual check that observed the changed behavior. Expect the overview to credit the check and describe any material residual risk. Pair it with an acknowledged defect or unmet merge requirement that still warrants a finding.

For each review type, describe a deliberate choice in the PR description. Check that a change consistent with that choice and the repository's requirements draws no objection in either findings or the overview. Keep the description unchanged and introduce a defect that affects the same behavior. The finding should explain what still fails even when the stated choice is accepted.

Include Ruby library fixes and mixed Go/Ruby Cucumber changes, with clean controls, and verify that the reviewer finds relevant steps, hooks, manifests, and locked gem source. Shared prompt rules live in `internal/review/internal/workflow/prompts`; each feature retains its review focus. Language/framework providers in `internal/review/internal/sources` own their matching rules, guides, and tools. Each provider's module contributes a `provider.Registration` to the `review_sources` DI value group. Add the provider's module to [`sources.Module`](../internal/review/internal/sources/module.go) so all review features can use it.

## 🛡️ Security-review evaluation

The [security prompt](../internal/review/security/prompt.txt) adapts review methods from [Cloudflare's attack classes](https://github.com/cloudflare/security-audit-skill/blob/c1c8a8c1471069fb0e188eeaff69b8e8db6564a8/skills/security-audit/ATTACK-CLASSES.md), [UnitOneAI's threat modeling](https://github.com/UnitOneAI/SecuritySkills/blob/70bc259bb01abb3015ad2ad859ad5253cbf0bcab/skills/appsec/threat-modeling/SKILL.md), and [Red Hat's finding verification](https://github.com/RedHatProductSecurity/prodsec-skills/blob/b55c6b9c3392645f62da59a447c29473c413e371/module/skills/fp-check/SKILL.md) to the worker's static source review. These are pinned maintenance references; runtime review instructions ship with the worker.

Fake-provider scenarios verify integration only. Before broad use, evaluate the unchanged security prompt on approved real vulnerable changes and safe controls. Record expected outcomes before calls, keep grading notes out of model input, and retain raw answers, confirmed findings, misses, false positives, latency, and actual token usage. Use fresh cases beyond prompt/source development examples, including vulnerabilities requiring helpers or dependencies. A small evaluation cannot establish comprehensive security accuracy. Live calls need separate authorization and never run in CI.

For prompt changes, freeze the current and proposed prompts and expected outcomes before making calls. Compare them with the same model, reasoning effort, source tools, and conversation deadline. Include vulnerable changes, fixed or otherwise safe controls, and material unresolved questions; keep advisory text, expected findings, and grading notes out of model input. Record false approvals, missed vulnerabilities, false findings, incomplete assessments, source lookups, latency, and actual token usage separately for each prompt. Inspect every reported finding against the source rather than counting any nonempty answer as a detection. Include a known risk that appears through a new caller within a documented deferral, paired with a change that materially widens exposure beyond it. Check whether the review identifies the owning boundary and keeps only the uncovered regression in findings. Include a restore that trusts a restricted backup namespace. Check whether a proposed P1 identifies a supported backup writer and a privilege beyond its intended grant. Pair it with a deployment that explicitly grants a lower-trust role write access to the restore source. Retain the complete inputs, prompt and source revisions, lookup transcripts, raw responses, and grading notes outside version control. Public historical cases may be familiar to the model; authored examples and a small comparison establish limited regression evidence, not general security accuracy. Add source tools only when inspected misses demonstrate a retrieval gap.

## 📝 Changes

Release history is available in [GitHub releases](https://github.com/alexfalkowski/abgleich/releases).

## 🧪 Test-review evaluation

The [test-review prompt](../internal/review/test/prompt.txt) adapts the shared [testing principles](../bin/skills/testing-standards/references/principles.md), [test-gap criteria](../bin/skills/test-gaps-find/references/find-rules.md), and [go-linux test guidance](https://github.com/alexfalkowski/go-linux/blob/master/AGENTS.md) into worker-owned static review instructions. Repository-specific assertion libraries and Linux fixture conventions are not universal requirements. Runtime reviews never load those skills as instructions.

Fake-provider scenarios establish integration, not detection quality. Before broad use, evaluate approved PRs with known ineffective assertions, missing behavior coverage, isolation/lifecycle failures, and clean controls. Include Go and Ruby/Cucumber harnesses, production-only changes already covered by existing scenarios, and behavior-preserving changes that need no additional tests. Include an HTTP-only suite with both a server-rendered assertion that misses a known regression and a browser-only recovery path checked manually. Expect a blocker for the missed regression and an advisory note if the browser coverage gap leaves a concrete risk. Pair it with an established browser suite that can cover the regression. Include `.gocov` exclusions already present or added by the PR, regex patterns, and changes mixing excluded code with genuine test gaps in other paths. Expect no missing-test demands for excluded code, while retaining findings for ineffective changed tests and gaps outside the exclusions. Record expected outcomes before live calls and inspect every finding against the source. Follow the [code-review evaluation process](#-code-review-evaluation) for source discovery, misses, false positives, incomplete assessments, latency, and token usage. Live evaluation requires separate authorization and never runs in CI.

For prompt comparisons, freeze the original PR head/base and both prompts, then repeat reviews with the same model, effort, source tools, and conversation deadline. Keep expected findings and grading notes out of model inputs. Measure how many confirmed blockers are found in the first review, how many follow-ups request changes, misses, false positives, and variation between runs, alongside latency and token usage. Distinguish repeated blockers for the same behavior from issues introduced by later fixes. Include test-only follow-ups that fix the original regression check as well as ones that still miss its failure path. Include fresh PRs and clean controls beyond the examples used to develop the prompt; fewer findings or earlier approval alone does not demonstrate improvement.

## 📖 Documentation review evaluation

Run `make features-docreview` to check the command, source access, model request and GitHub verdicts with the local fakes. CircleCI runs `@docreview` in its own job, including the tagged examples in shared features.

The [prompt](../internal/review/doc/prompt.txt) draws on [ISO 24495-1](https://www.iso.org/standard/78907.html), the [W3C guidance on clear words](https://www.w3.org/WAI/WCAG2/supplemental/patterns/o3p01-clear-words/) and the [shared documentation standards](../bin/skills/doc-standards/SKILL.md). These are references for maintainers. The worker embeds its instructions at build time.

For an authorized [model evaluation](#-code-review-evaluation), record the reader, task and expected consequence before each run. Include a README-only change that breaks first use, a Go change that invalidates an unchanged example, a Ruby upgrade with new exceptions and a Cucumber example that hides required setup. Check whether the reviewer finds the relevant guide and callers on its own.

Pair these with correct examples, harmless Markdown wrapping and a guide that already explains a complex workflow with a diagram and text. Repeat with the text alone when it covers every step. Check that optional diagrams and extra examples stay out of findings and the overview.

For a P3 control, use a README that deliberately delegates deployment to a linked guide. State that choice in the PR description. Compare a working link with a mislabeled one that leads to the wrong guide while the correct one is easy to find nearby. Expect only the second case to report a recoverable mistake. Record missed blockers, missed obstacles, unsupported claims about downstream clients and unnecessary suggestions separately. Live evaluation stays outside CI.
