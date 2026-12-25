package release

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/encoding/codec"
	"github.com/alexfalkowski/go-service/v4/encoding/hjson"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
	"golang.org/x/mod/semver"
)

const manifestPath = "area/apps/apps.hjson"

var errAmbiguousTarget = errors.New("release: target could not be determined")

type releaseTarget struct {
	// Service names the single application whose version changed in the merge.
	Service string

	// Version selects logs for the version recorded at the merge commit.
	Version string
}

func findTarget(ctx context.Context, service github.Service, repo *github.Repository, pull *github.PullRequest) (releaseTarget, error) {
	files, err := service.ListPullRequestFiles(ctx, repo, pull)
	if err != nil {
		return releaseTarget{}, err
	}

	for _, file := range files {
		if file.GetFilename() != manifestPath {
			continue
		}

		if file.GetStatus() != "modified" {
			return releaseTarget{}, errAmbiguousTarget
		}

		return compareReleaseManifests(ctx, service, repo, pull.GetMergeCommitSHA())
	}

	return releaseTarget{}, nil
}

func compareReleaseManifests(ctx context.Context, service github.Service, repo *github.Repository, sha string) (releaseTarget, error) {
	commit, err := service.GetCommit(ctx, repo, sha)
	if err != nil {
		return releaseTarget{}, err
	}
	// The first parent is the deployment branch immediately before the merge.
	parents := commit.GetParents()
	if len(parents) == 0 || strings.IsEmpty(parents[0].GetSHA()) {
		return releaseTarget{}, errAmbiguousTarget
	}

	priorApps, err := readReleaseVersions(ctx, service, repo, parents[0].GetSHA())
	if err != nil {
		return releaseTarget{}, err
	}
	currentApps, err := readReleaseVersions(ctx, service, repo, sha)
	if err != nil {
		return releaseTarget{}, err
	}

	return compareReleaseVersions(priorApps, currentApps)
}

func readReleaseVersions(ctx context.Context, service github.Service, repo *github.Repository, sha string) (map[string]string, error) {
	entries, err := service.ListSourceFiles(ctx, repo, sha)
	if err != nil {
		return nil, err
	}

	for _, entry := range entries {
		if entry.GetPath() != manifestPath {
			continue
		}
		if !github.IsRegularSourceFile(entry) {
			return nil, errAmbiguousTarget
		}
		blobs, err := service.ReadSourceFiles(ctx, repo, sha, []*github.TreeEntry{entry})
		if err != nil {
			return nil, err
		}
		return manifestApplications(blobs[manifestPath])
	}
	return nil, errAmbiguousTarget
}

func compareReleaseVersions(priorApps, currentApps map[string]string) (releaseTarget, error) {
	if len(priorApps) != len(currentApps) {
		return releaseTarget{}, errAmbiguousTarget
	}
	var target releaseTarget
	for name, version := range currentApps {
		oldVersion, found := priorApps[name]
		if !found {
			return releaseTarget{}, errAmbiguousTarget
		}
		if oldVersion != version {
			if !strings.IsEmpty(target.Service) || !validReleaseVersion(version) {
				return releaseTarget{}, errAmbiguousTarget
			}
			target = releaseTarget{Service: name, Version: version}
		}
	}
	return target, nil
}

type manifestApplication struct {
	// Name matches the application across the merge and its first parent.
	Name string `json:"name"`

	// Version records the release selected for this application in the manifest.
	Version string `json:"version"`
}

type applicationManifest struct {
	// Applications lists the workloads whose versions are compared to identify the release.
	Applications []manifestApplication `json:"applications"`
}

func manifestApplications(data string) (map[string]string, error) {
	var manifest applicationManifest
	err := hjson.NewEncoder().Decode(strings.NewReader(data), &manifest, codec.WithDiscardUnknown())
	if err != nil || len(manifest.Applications) == 0 {
		return nil, errAmbiguousTarget
	}

	versions := make(map[string]string, len(manifest.Applications))
	for _, app := range manifest.Applications {
		if !validWorkload(app.Name) || strings.IsEmpty(app.Version) {
			return nil, errAmbiguousTarget
		}
		if _, exists := versions[app.Name]; exists {
			return nil, errAmbiguousTarget
		}
		versions[app.Name] = app.Version
	}
	return versions, nil
}

func validReleaseVersion(version string) bool {
	semVersion := "v" + strings.TrimPrefix(version, "v")
	if len(semVersion) > 96 {
		return false
	}
	// Canonical expands abbreviated versions. Releases require all three components.
	canonical := semver.Canonical(semVersion)
	build := semver.Build(semVersion)
	return canonical+build == semVersion
}

func validWorkload(name string) bool {
	if strings.IsEmpty(name) || len(name) > 63 {
		return false
	}
	const letters = "abcdefghijklmnopqrstuvwxyz"
	startsWithLetter := strings.Contains(letters, name[:1])
	validCharacters := strings.IsEmpty(strings.Trim(name, letters+"0123456789-"))
	return startsWithLetter && validCharacters && !strings.HasSuffix(name, "-")
}
