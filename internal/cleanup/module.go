package cleanup

import "github.com/alexfalkowski/go-signal/v2"

// Module registers an independent cleanup job only when configured.
var Module = signal.Module(signal.Constructor(NewReconciler), signal.Register(RegisterJob))
