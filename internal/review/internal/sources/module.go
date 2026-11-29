package sources

import (
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/cucumber"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/golang"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/ruby"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-signal/v2"
)

// Module constructs registered source strategies and their shared transports.
// Review configuration supplies provider.Config; omission disables construction.
var Module = signal.Module(
	golang.Module,
	ruby.Module,
	cucumber.Module,
	signal.Constructor(NewRegistry),
)

// NewDefaultRegistry constructs the Go, Ruby, and Cucumber strategies used
// by Module. A nil config omits providers that require outbound clients.
func NewDefaultRegistry(lc signal.Lifecycle, cfg *provider.Config, fs *os.FS) (*Registry, error) {
	goProvider, err := golang.NewProvider(lc, cfg, fs)
	if err != nil {
		return nil, err
	}
	rubyProvider, err := ruby.NewProvider(lc, cfg, fs)
	if err != nil {
		return nil, err
	}

	return NewRegistry(RegistryParams{
		Providers: []provider.Strategy{goProvider.Strategy, rubyProvider.Strategy, cucumber.NewProvider().Strategy},
	}), nil
}
