package pr

import "github.com/alexfalkowski/go-signal/v2"

// Module provides pull-request event dispatch and registers the ready comment.
var Module = signal.Module(
	signal.Constructor(NewDispatcher),
	signal.Register(Register),
)
