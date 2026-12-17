package security

import "github.com/alexfalkowski/go-signal/v2"

// Module registers the exact command and its optional independent queue job.
var Module = signal.Module(signal.Constructor(NewCommand), signal.Register(Register))
