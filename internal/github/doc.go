// Package github provides owner-wide discovery and repository access through
// Service, using go-github for REST reads and merges, and GraphQL rebase and
// auto-merge requests and automation history. The worker loads the App private key
// at startup. Rebases, auto-merge enablement, and immediate merges are guarded by
// the expected PR head SHA.
// Signing and installation token renewal are delegated to ghinstallation.
// Webhook verifies raw GitHub deliveries; worker and comment requests share Service.
// Snapshot completeness, label membership, and timeline timestamp extraction
// belong here; callers decide whether those facts authorize automation.
// Service composes private packages for API transport, pinned source access,
// and native reviews. The service decorator logs accepted actions. The source
// reader caches validated trees and blobs when go-service's in-memory ttlcache
// is configured. Mutable GitHub state is always read fresh, and cache errors
// fall back to GitHub.
package github
