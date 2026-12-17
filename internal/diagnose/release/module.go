package release

import "github.com/alexfalkowski/go-signal/v2"

// Module registers the serial release command and its independent job.
var Module = signal.Module(signal.Constructor(NewCommand), signal.Register(RegisterCommand, RegisterJob))
