package health

import "github.com/alexfalkowski/go-signal/v2"

// Module registers process health checks and their observers before startup.
var Module = signal.Module(signal.Register(Register))
