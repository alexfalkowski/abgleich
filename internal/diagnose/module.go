package diagnose

import (
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/circleci"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/pulumi"
	"github.com/alexfalkowski/abgleich/internal/diagnose/internal/telemetry"
	"github.com/alexfalkowski/abgleich/internal/diagnose/release"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module registers release diagnosis and its evidence sources.
var Module = signal.Module(
	signal.Constructor(releaseConfig, telemetryConfig),
	pulumi.Module,
	circleci.Module,
	telemetry.Module,
	release.Module,
)
