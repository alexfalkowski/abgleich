package http

import "github.com/alexfalkowski/go-signal/v2"

// Module wires inbound GitHub webhook handling into the shared HTTP server.
var Module = signal.Module(
	signal.Constructor(NewHandler),
	signal.Register(Register),
)
