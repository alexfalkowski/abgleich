package pulumi

import "github.com/alexfalkowski/go-signal/v2"

// Module provides the Pulumi service for diagnosis commands.
var Module = signal.Module(signal.Constructor(NewService))
