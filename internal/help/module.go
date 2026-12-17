package help

import "github.com/alexfalkowski/go-signal/v2"

// Module registers the help comment command before startup.
var Module = signal.Module(
	signal.Constructor(NewCommand),
	signal.Register(RegisterCommand),
)
