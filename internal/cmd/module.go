package cmd

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/automerge"
	"github.com/alexfalkowski/abgleich/internal/cleanup"
	"github.com/alexfalkowski/abgleich/internal/commands"
	"github.com/alexfalkowski/abgleich/internal/config"
	"github.com/alexfalkowski/abgleich/internal/diagnose"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/health"
	"github.com/alexfalkowski/abgleich/internal/help"
	"github.com/alexfalkowski/abgleich/internal/pr"
	"github.com/alexfalkowski/abgleich/internal/review"
	"github.com/alexfalkowski/abgleich/internal/scheduler"
	"github.com/alexfalkowski/abgleich/internal/status"
	"github.com/alexfalkowski/abgleich/internal/summarise"
	"github.com/alexfalkowski/abgleich/internal/transport/http"
	"github.com/alexfalkowski/go-service/v4/module"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module composes the worker and shared service modules.
var Module = signal.Module(
	module.Server,
	config.Module,
	github.Module,
	commands.Module,
	pr.Module,
	automerge.Module,
	cleanup.Module,
	help.Module,
	status.Module,
	ai.Module,
	review.Module,
	summarise.Module,
	diagnose.Module,
	http.Module,
	scheduler.Module,
	health.Module,
)
