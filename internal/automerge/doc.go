// Package automerge applies ordered Dependabot, label, and rebase strategies in
// opted-in repositories. All merge automation requires both branches in the
// discovered repository; fork PRs are ignored. The internal strategy package owns
// policy and fresh pre-mutation checks. NewReconciler sets strategy order and
// the reconciler owns repository opt-in. GitHub access and mutations belong to github.
// Coordinator serializes scheduled sweeps and queued repository notifications,
// preserving another pass for events received during a check. Module connects
// its lifecycle and uses RegisterJob to register the automerge sweep.
// Config supplies Dependabot repository exclusions and the final CI signal for
// event-driven rebasing. Exclusions retain explicit label opt-in and existing
// auto-merge rebasing. Scheduled recovery does not require the final CI signal.
// Command handles automerge PR comments by adding the existing opt-in label.
// Reconciler also exposes read-only policy assessment for status reporting.
// Shared dispatch belongs to commands and inbound HTTP handling to transport/http.
package automerge
