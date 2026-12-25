package source

import (
	"github.com/alexfalkowski/go-service/v4/cache"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/time"
	"github.com/google/go-github/v93/github"
)

const (
	cacheKind      = "ttlcache"
	sourceCacheTTL = 15 * time.Minute
)

type cachedSourceFile struct {
	// Content holds validated text, including the empty string for an empty file.
	Content string `json:"content"`

	// Binary distinguishes an excluded binary blob from an empty text file.
	Binary bool `json:"binary"`
}

type cachedAccess struct {
	// Access reads trees and blobs when the cache misses or fails.
	Access
	cache *cache.Cache
}

// ListSourceFiles reuses validated trees by repository identity and revision.
// Cache misses or failures fall back to the wrapped source access; successful reads
// are retained when the cache accepts them.
func (s *cachedAccess) ListSourceFiles(ctx context.Context, repo *github.Repository, revision string) ([]*github.TreeEntry, error) {
	if err := validateSourceRequest(repo, revision, nil); err != nil {
		return nil, err
	}

	key := strings.Concat("review-source:", repo.GetNodeID(), ":tree:", revision)
	var cached []*github.TreeEntry
	if ok, _ := s.cache.Get(ctx, key, &cached); ok {
		return cached, ctx.Err()
	}

	entries, err := s.Access.ListSourceFiles(ctx, repo, revision)
	if err == nil {
		_ = s.cache.Persist(ctx, key, &entries, sourceCacheTTL)
	}
	return entries, err
}

// ReadSourceFiles reuses validated text and binary exclusions by repository
// identity and blob SHA. Cache misses are fetched together from the wrapped
// reader; cache failures do not prevent source reads.
func (s *cachedAccess) ReadSourceFiles(ctx context.Context, repo *github.Repository, revision string, files []*github.TreeEntry) (map[string]string, error) {
	if err := validateSourceRequest(repo, revision, files); err != nil {
		return nil, err
	}

	prefix := strings.Concat("review-source:", repo.GetNodeID(), ":blob:")
	contents := make(map[string]string, len(files))

	var missing []*github.TreeEntry
	for _, file := range files {
		var source cachedSourceFile
		ok, _ := s.cache.Get(ctx, prefix+file.GetSHA(), &source)
		if !ok {
			missing = append(missing, file)
			continue
		}
		if !source.Binary {
			contents[file.GetPath()] = source.Content
		}
	}
	if len(missing) == 0 {
		return contents, ctx.Err()
	}

	current, err := s.Access.ReadSourceFiles(ctx, repo, revision, missing)
	if err != nil {
		return nil, err
	}

	for _, file := range missing {
		content, ok := current[file.GetPath()]
		if ok {
			contents[file.GetPath()] = content
		}

		// Cache failures, including oversized values, must never limit source reads.
		_ = s.cache.Persist(ctx, prefix+file.GetSHA(), &cachedSourceFile{Content: content, Binary: !ok}, sourceCacheTTL)
	}

	return contents, ctx.Err()
}
