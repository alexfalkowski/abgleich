package github

import "github.com/alexfalkowski/abgleich/internal/github/internal/source"

// TreeBlob re-exports [source.TreeBlob].
const TreeBlob = source.TreeBlob

// TreeDirectory re-exports [source.TreeDirectory].
const TreeDirectory = source.TreeDirectory

// IsRegularSourceFile reports whether an entry identifies an ordinary file blob.
func IsRegularSourceFile(entry *TreeEntry) bool {
	return source.IsRegularSourceFile(entry)
}

// IsSubmodule reports whether an entry identifies a gitlink to a pinned commit.
func IsSubmodule(entry *TreeEntry) bool {
	return source.IsSubmodule(entry)
}
