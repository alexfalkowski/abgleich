package sources

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

// ChangedFile pairs GitHub's change metadata with the pinned source evidence.
type ChangedFile struct {
	// File is the changed-file metadata, including any patch GitHub supplied.
	File *github.CommitFile
	// Revision is the head or base used for the source read.
	Revision string
	// Source is the pinned text or the notice explaining its omission.
	Source string
	// EmptyDiff marks an omitted patch with zero line counts and verified empty or unchanged text.
	EmptyDiff bool
}

// ReadChanges collects source evidence for each changed file in input order.
// It records missing patches separately from omitted binaries and reads deleted
// files at the base revision.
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

	changes := make([]ChangedFile, 0, len(files))
	for _, file := range files {
		var (
			revision string
			contents map[string]string
		)
		if file.GetStatus() == github.FileRemoved {
			revision = s.baseSHA
			contents = baseSource
		} else {
			revision = s.headSHA
			contents = headSource
		}

		changes = append(changes, ChangedFile{File: file, Revision: revision, Source: contents[file.GetFilename()]})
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
		filename := file.GetFilename()
		key := strings.Concat(change.Revision, ":", filename)
		if !strings.IsEmpty(file.GetPatch()) || slices.Contains(s.binary, key) {
			continue
		}

		if s.canVerifyEmptyDiff(file, key) {
			switch file.GetStatus() {
			case "added", github.FileRemoved:
				change.EmptyDiff = strings.IsEmpty(change.Source)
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
			s.unavailable(strings.Concat("patch for ", filename))
		}
	}
	return nil
}

func (s *Session) canVerifyEmptyDiff(file *github.CommitFile, key string) bool {
	if _, verified := s.files[key]; !verified {
		return false
	}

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
