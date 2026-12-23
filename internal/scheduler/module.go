package scheduler

import "github.com/alexfalkowski/go-signal/v2"

// Module provides the shared scheduler and connects it to startup and shutdown.
var Module = signal.Module(signal.Constructor(NewTracer, NewScheduler), signal.Register(Register))
