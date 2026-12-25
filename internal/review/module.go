package review

import (
	"github.com/alexfalkowski/abgleich/internal/review/code"
	"github.com/alexfalkowski/abgleich/internal/review/doc"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources"
	"github.com/alexfalkowski/abgleich/internal/review/internal/workflow"
	"github.com/alexfalkowski/abgleich/internal/review/security"
	"github.com/alexfalkowski/abgleich/internal/review/test"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module composes optional review commands, their aggregate, and shared source access.
// Each feature registers its own handler and independently scheduled queue.
var Module = signal.Module(
	signal.Constructor(codeConfig, securityConfig, testConfig, docConfig, sourceConfig),
	sources.Module,
	workflow.Module,
	code.Module,
	security.Module,
	test.Module,
	doc.Module,
	signal.Register(Register),
)
