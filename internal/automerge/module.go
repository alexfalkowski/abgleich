package automerge

import "github.com/alexfalkowski/go-signal/v2"

// Module provides Dependabot, label, and rebase strategies in precedence order,
// connects the coordinator, and registers its sweep and command before startup.
var Module = signal.Module(
	signal.Constructor(NewReconciler, NewCommand, NewTracer, NewCoordinator),
	signal.Register(registerCoordinator),
	signal.Register(RegisterJob, RegisterCommand),
)
