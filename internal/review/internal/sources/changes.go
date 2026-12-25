package sources

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// ChangedFile describes the patch and any source limitations for the initial review.
type ChangedFile struct {
	// File is the changed-file metadata, including any patch GitHub supplied.
	File *github.CommitFile
	// Omission explains why a full file cannot be read through the source tools.
	Omission string
	key      string
	// EmptyDiff marks an omitted patch with zero line counts and verified empty or unchanged text.
	EmptyDiff bool
}

// ReadChanges validates and caches changed files before sharing patches in input
// order. Only a subsequent tool request supplies full text to the reviewer.
func (s *Session) ReadChanges(ctx context.Context, files []*github.CommitFile) ([]ChangedFile, error) {
	var headFiles, baseFiles []string
	for _, file := range files {
		if file.GetStatus() == github.FileRemoved {
			baseFiles = append(baseFiles, file.GetFilename())
		} else {
			headFiles = append(headFiles, file.GetFilename())
		}
	}

	headSource, err := s.repositoryFiles(ctx, s.headSHA, headFiles)
	if err != nil {
		return nil, err
	}

	baseSource, err := s.repositoryFiles(ctx, s.baseSHA, baseFiles)
	if err != nil {
		return nil, err
	}

	s.deleted = baseFiles
	changes := make([]ChangedFile, len(files))
	for i, file := range files {
		change := &changes[i]
		change.File = file
		revision, contents := s.headSHA, headSource
		if file.GetStatus() == github.FileRemoved {
			revision, contents = s.baseSHA, baseSource
		}

		filename := file.GetFilename()
		change.key = strings.Concat(revision, ":", filename)
		if _, verified := s.files[change.key]; !verified || slices.Contains(s.binary, change.key) {
			change.Omission = contents[filename]
		}
	}

	if err := s.checkPatches(ctx, changes); err != nil {
		return nil, err
	}

	return changes, nil
}

func (s *Session) checkPatches(ctx context.Context, changes []ChangedFile) error {
	var head, base map[string]string
	for i := range changes {
		change := &changes[i]
		file := change.File
		if !strings.IsEmpty(file.GetPatch()) || slices.Contains(s.binary, change.key) {
			continue
		}

		if change.canVerifyEmptyDiff() {
			switch file.GetStatus() {
			case "added", github.FileRemoved:
				change.EmptyDiff = strings.IsEmpty(s.files[change.key])
			case "modified", "renamed":
				// A binary-to-text replacement can also have zero line counts.
				if base == nil {
					entries, err := s.treeEntries(ctx, s.baseSHA)
					if err != nil {
						return err
					}

					base = regularBlobIDs(entries)
					head = regularBlobIDs(s.trees[s.headSHA])
				}
				change.EmptyDiff = sameRegularBlob(file, head, base)
			}
		}

		if !change.EmptyDiff {
			s.unavailable(strings.Concat("patch for ", file.GetFilename()))
		}
	}
	return nil
}

func (c *ChangedFile) canVerifyEmptyDiff() bool {
	if !strings.IsEmpty(c.Omission) {
		return false
	}

	file := c.File
	zeroAdditions := file.Additions != nil && file.GetAdditions() == 0
	zeroDeletions := file.Deletions != nil && file.GetDeletions() == 0
	zeroChanges := file.Changes != nil && file.GetChanges() == 0
	return zeroAdditions && zeroDeletions && zeroChanges
}

func sameRegularBlob(file *github.CommitFile, head, base map[string]string) bool {
	var previous string
	if file.GetStatus() == "renamed" {
		previous = file.GetPreviousFilename()
	} else {
		previous = file.GetFilename()
	}

	return !strings.IsEmpty(base[previous]) && base[previous] == head[file.GetFilename()]
}

func regularBlobIDs(entries []*github.TreeEntry) map[string]string {
	ids := make(map[string]string, len(entries))
	for _, entry := range entries {
		if github.IsRegularSourceFile(entry) {
			ids[entry.GetPath()] = entry.GetSHA()
		}
	}
	return ids
}
