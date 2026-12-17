package source

import (
	"github.com/alexfalkowski/abgleich/internal/github/internal/api"
	"github.com/alexfalkowski/go-service/v3/cache"
	"github.com/alexfalkowski/go-service/v3/cache/config"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/google/go-github/v93/github"
)

// Access reads validated repository trees and blobs at pinned revisions.
type Access interface {
	// ListSourceFiles returns a complete tree, including nonregular entries as metadata.
	ListSourceFiles(ctx context.Context, repo *github.Repository, revision string) ([]*github.TreeEntry, error)

	// ReadSourceFiles returns complete regular text blobs keyed by path and omits binaries.
	ReadSourceFiles(ctx context.Context, repo *github.Repository, revision string, files []*github.TreeEntry) (map[string]string, error)
}

// NewAccess enables shared source retention only when a ttlcache backend is available.
func NewAccess(client *api.Client, cfg *config.Config, shared *cache.Cache) Access {
	remote := &remoteAccess{client: client}
	if shared != nil && cfg.IsEnabled() && cfg.Kind == cacheKind {
		return &cachedAccess{Access: remote, cache: shared}
	}

	return remote
}

type remoteAccess struct {
	client *api.Client
}
