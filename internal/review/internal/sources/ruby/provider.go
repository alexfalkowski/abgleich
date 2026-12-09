package ruby

import (
	_ "embed"
	"path"

	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/encoding/json"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/strings"
	transporthttp "github.com/alexfalkowski/go-service/v3/transport/http"
	"github.com/alexfalkowski/go-service/v3/transport/retry"
	"github.com/alexfalkowski/go-signal/v2"
)

//go:embed prompt.txt
var guide string

// NewProvider constructs credential-free RubyGems access without remote calls.
func NewProvider(lc signal.Lifecycle, cfg *provider.Config, fs *os.FS) (provider.Registration, error) {
	if !cfg.IsEnabled() {
		return provider.Registration{}, nil
	}

	const configPath = "review.gem_registry"
	registry := *cfg.GemRegistry
	if registry.Retry == nil {
		registry.Retry = &retry.Config{Attempts: 2}
	}

	opts, err := provider.ClientOptions(lc, &registry, fs)
	if err != nil {
		return provider.Registration{}, errors.Prefix(configPath, err)
	}
	connection, endpoint, err := transporthttp.NewClientFromConfig(&registry, opts...)
	if err != nil {
		return provider.Registration{}, errors.Prefix(configPath, err)
	}
	if err := provider.ValidateEndpoint(endpoint); err != nil {
		return provider.Registration{}, errors.Prefix(configPath, err)
	}
	connection.CheckRedirect = func(request *http.Request, via []*http.Request) error {
		if request.URL.User != nil {
			return http.ErrUseLastResponse
		}
		return http.SameOriginRedirect(request, via)
	}

	return provider.Registration{Strategy: &Provider{client: connection, gemRegistry: strings.TrimRight(endpoint.String(), "/")}}, nil
}

// Provider shares a credential-free RubyGems HTTP client across review commands.
// Its tools keep verified compressed archives independently for each review.
type Provider struct {
	client      *http.Client
	gemRegistry string
}

// Matches selects Ruby support for Ruby source or a Bundler manifest/lockfile.
func (*Provider) Matches(paths []string) bool {
	for _, name := range paths {
		switch path.Ext(name) {
		case ".rb", ".gemspec":
			return true
		}

		switch path.Base(name) {
		case "Gemfile", "Gemfile.lock":
			return true
		}
	}

	return false
}

// Guide returns worker-owned Ruby review instructions.
func (*Provider) Guide() string { return guide }

// Tools binds Ruby lookup and an independent archive cache to one review.
func (p *Provider) Tools(repository provider.Repository, budget *provider.Budget) []ai.Tool {
	s := &session{provider: p, repository: repository, bytesRead: &budget.GemBytesRead}
	return []ai.Tool{
		{
			Name: "read_ruby_dependency", Parameters: provider.Schema("manifest", "gem", "platform", "path", "start_line", "end_line"), Call: s.dependencyTool,
			Description: "Read a public Ruby gem at the exact version in the reviewed Gemfile.lock. " +
				"manifest: repository-relative lockfile; gem: locked name; platform: locked platform, or ruby for a generic gem; " +
				"path: exact file or directory (. lists files). Optional inclusive one-based start_line/end_line select an excerpt; set both null for a whole file. " +
				"Archives are checksum verified. No arbitrary versions or URLs. Inspect Git, local, and vendored dependencies through repository source.",
		},
	}
}

type session struct {
	provider   *Provider
	repository provider.Repository
	gems       map[string][]byte
	bytesRead  *int64
}

func (s *session) dependencyTool(ctx context.Context, input string) (string, error) {
	var args rubyDependencyRequest
	if err := json.Unmarshal(strings.Bytes(input), &args); err != nil {
		return strings.Empty, errors.Prefix("review: invalid Ruby dependency lookup", provider.ErrInvalidLookup)
	}

	return s.rubyDependency(ctx, args)
}
