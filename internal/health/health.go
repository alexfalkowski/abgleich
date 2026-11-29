package health

import (
	"github.com/alexfalkowski/go-health/v2/checker"
	"github.com/alexfalkowski/go-health/v2/server"
	"github.com/alexfalkowski/go-service/v3/env"
	"github.com/alexfalkowski/go-service/v3/health"
)

const noopCheck = "noop"

// Register installs connectivity, liveness, and readiness observers for name
// before the health server starts. Supply a validated health configuration.
func Register(name env.Name, srv *server.Server, cfg *Config) error {
	regs := health.Registrations{
		server.NewRegistration(noopCheck, cfg.Duration.Duration(), checker.NewNoopChecker()),
		server.NewOnlineRegistration(cfg.Timeout.Duration(), cfg.Duration.Duration()),
	}

	service := name.String()
	srv.Register(service, regs...)

	if err := srv.Observe(service, "healthz", "online"); err != nil {
		return err
	}
	if err := srv.Observe(service, "livez", noopCheck); err != nil {
		return err
	}

	return srv.Observe(service, "readyz", noopCheck)
}
