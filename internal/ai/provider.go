package ai

import (
	"github.com/alexfalkowski/abgleich/internal/ai/internal/openai"
	"github.com/alexfalkowski/go-service/v3/bytes"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/url"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-service/v3/telemetry/logger"
	transporthttp "github.com/alexfalkowski/go-service/v3/transport/http"
	"github.com/alexfalkowski/go-service/v3/transport/http/breaker"
	"github.com/alexfalkowski/go-signal/v2"
)

// Provider runs one conversation without retries or persistent response storage.
// Features own instructions, source authorization, tools, and generation budgets.
type Provider interface {
	// Generate rejects refused, partial, failed, or empty results and observes
	// cancellation, the conversation deadline, and BeforeRequest on every turn.
	Generate(ctx context.Context, prompt Prompt) (*Completion, error)
}

// RegistryParams supplies startup configuration and provider lifecycle dependencies.
type RegistryParams struct {
	// In marks this struct as an injected dependency group.
	signal.In

	// Config defines optional provider connections and credential sources.
	Config *Config

	// FS resolves explicit credential and client TLS sources once at startup.
	FS *os.FS

	// Logger records outcomes without prompts, responses, or credentials.
	Logger *logger.Logger

	// Lifecycle closes provider pools during shutdown.
	Lifecycle signal.Lifecycle
}

// NewRegistry constructs named provider connections without contacting providers.
// Missing or empty credentials fail startup. A nil configuration disables AI.
func NewRegistry(params RegistryParams) (*Registry, error) {
	if !params.Config.IsEnabled() {
		return nil, nil
	}

	connections := params.Config.Providers
	registry := &Registry{providers: make(map[string]Provider)}
	if len(connections) == 0 {
		return nil, errors.New("ai: requires provider connections")
	}

	for name, config := range connections {
		if strings.IsEmpty(strings.TrimSpace(name)) {
			return nil, errors.New("ai: invalid provider connection")
		}
		if config.Kind != ProviderOpenAI {
			return nil, errors.New("ai: unsupported provider kind")
		}

		key, err := params.FS.ReadSource(config.APIKey)
		apiKey := strings.TrimSpace(bytes.String(key))
		if err != nil || strings.IsEmpty(apiKey) {
			return nil, errors.Prefix("ai: "+name, errors.New("api key unavailable"))
		}

		cfg := config.Client
		endpoint, err := url.ParseSecureURL(cfg.Endpoint)
		if err != nil {
			return nil, errors.Prefix("ai.providers."+name+".client", err)
		}
		connection, err := transporthttp.NewClient(
			transporthttp.WithClientLifecycle(params.Lifecycle),
			transporthttp.WithClientFS(params.FS),
			transporthttp.WithClientTLS(cfg.TLS),
			transporthttp.WithClientBreaker(breaker.NewConfig(cfg.Breaker)),
			transporthttp.WithClientTimeout(config.GetTimeout()),
		)
		if err != nil {
			return nil, errors.Prefix("ai.providers."+name+".client", err)
		}

		registry.providers[name] = &loggingProvider{
			Provider: openai.NewProvider(name, apiKey, endpoint.String(), connection),
			logger:   params.Logger, name: name, kind: config.Kind,
		}
	}

	return registry, nil
}

// Registry resolves feature selections to startup-owned provider connections.
type Registry struct {
	providers map[string]Provider
}

// Select resolves an enabled feature's named provider connection.
func (r *Registry) Select(name string) (Provider, error) {
	if r == nil {
		return nil, errors.New("requires AI configuration")
	}
	selected, ok := r.providers[name]
	if !ok {
		return nil, errors.New("ai: unknown or missing provider connection")
	}
	return selected, nil
}
