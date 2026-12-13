package source

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v3/cache"
	"github.com/alexfalkowski/go-service/v3/cache/config"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/google/go-github/v93/github"
)

// Reader reads validated repository trees and blobs at pinned revisions.
type Reader interface {
	// ListSourceFiles returns a complete tree, including nonregular entries as metadata.
	ListSourceFiles(ctx context.Context, repo *github.Repository, revision string) ([]*github.TreeEntry, error)

	// ReadSourceFiles returns complete regular text blobs keyed by path and omits binaries.
	ReadSourceFiles(ctx context.Context, repo *github.Repository, revision string, files []*github.TreeEntry) (map[string]string, error)
}

// NewReader enables shared source retention only when a ttlcache backend is available.
func NewReader(client *api.Client, cfg *config.Config, shared *cache.Cache) Reader {
	remote := &remoteReader{client: client}
	if shared != nil && cfg.IsEnabled() && cfg.Kind == cacheKind {
		return &cachingReader{Reader: remote, cache: shared}
	}

	return remote
}

type remoteReader struct {
	client *api.Client
}
