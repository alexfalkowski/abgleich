# Accepted design for the runtime

Part of the [accepted-design index](../accepted-design.md).

## Comment command overlap

Scope webhook overlap protection to each registered serial command name.
Different serial commands can run at the same time, including on the same PR.
Concurrent review commands share a separate pair of delivery slots.

[Webhook delivery](../../commands.md#-webhook-delivery)

## Job registration and scheduling

Each feature module registers its own named job before startup through
`Scheduler.Register` or `Scheduler.RegisterTriggered`. Names are unique.
Keep the scheduler independent of the feature packages.

Follow the [shared Go composition conventions](../../../bin/skills/go-standards/references/conventions.md#user-facing-apis).
Use `review.Module` to assemble reviews. Each feature registers its own command and job. The parent `review.Register` registers only `/ab review` with the same factory, so all reviews share one publication gate. Keeping assembly in the modules avoids maintaining duplicate lists of features and source providers.

A caller supplying a lifecycle starts the automerge coordinator before the scheduler and stops it
after the scheduler.

Keep tracing and outcome logging together so each run uses one sampling decision.
The [scheduler](../../../internal/scheduler/telemetry.go) decorates scheduled
and queued handlers at registration. The [automerge decorator](../../../internal/automerge/telemetry.go)
traces only repository events so sweeps keep the scheduler's trace. Direct callers
pass each package's `NewTracer()` result to `NewScheduler` or `NewCoordinator`,
as the modules do.

Jobs start immediately and then run on independent schedules with per-job
deadlines and overlap protection. Skip scheduled starts missed during active
work. Review queue notifications wake the existing job and share its deadline
and overlap protection. Thread maintenance runs on the schedule.

[Scheduler](../../../internal/scheduler/scheduler.go) ·
[Job loop](../../../internal/scheduler/job.go) ·
[Scheduling scenarios](../../../test/features/automerge/schedule.feature)

## Shutdown and health

Handlers observe cancellation and return the complete outcome. Use
`go-sync` for synchronization and error aggregation. Shutdown cancels all
jobs before waiting and preserves failures with their job names. Follow the
[shared background-work guidance](../../../bin/skills/reliability-standards/references/nfr-capture.md#background-work-and-recovery)
for cancellation and client shutdown.

Readiness and liveness describe the process independently of job failures,
conflicts, or timeouts. Keep structured job-outcome and overrun logs for
monitoring.

[Health observers](../../../internal/health/health.go) ·
[Health scenarios](../../../test/features/health/observability.feature) ·
[Operations guide](../../operations.md)
