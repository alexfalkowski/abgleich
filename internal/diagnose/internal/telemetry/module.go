package telemetry

import "github.com/alexfalkowski/go-signal/v2"

// Module provides the optional telemetry client and registers its pool cleanup.
var Module = signal.Module(signal.Constructor(NewClient))
