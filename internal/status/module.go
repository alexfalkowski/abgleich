package status

import "github.com/alexfalkowski/go-signal/v2"

// Module registers the status comment command before startup.
var Module = signal.Module(
	signal.Constructor(NewCommand),
	signal.Register(RegisterCommand),
)
