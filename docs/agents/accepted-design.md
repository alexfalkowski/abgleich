# Accepted design

The area files carry the same weight as [AGENTS.md](../../AGENTS.md). Follow the
[shared accepted-design guidance](../../bin/AGENTS.md#downstream-repository-defaults).

- [GitHub automation](accepted-design/automation.md) covers reconciliation,
  repository eligibility, label consent, and guarded mutations.
- [Runtime](accepted-design/runtime.md) covers independent jobs, shutdown,
  and health reporting.
- [AI summaries](accepted-design/summaries.md) covers consent, patch context,
  and one published summary per PR.
- [AI reviews](accepted-design/reviews.md) covers per-feature queues,
  inference, verdicts, review history, and thread maintenance.
- [Review sources](accepted-design/review-sources.md) covers revision-pinned
  source, external dependencies, inspection limits, and caching.
- [Project workflow](accepted-design/project-workflow.md) covers the
  Cucumber harness, checked-in configuration, and model evaluation.
