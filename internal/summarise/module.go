package summarise

import "github.com/alexfalkowski/go-signal/v2"

// Module registers the command and, when configured, its independent job.
var Module = signal.Module(signal.Constructor(NewCommand), signal.Register(RegisterCommand, RegisterJob))
