package golang

import "github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"

type dependencyRequest struct {
	// Manifest selects the repository's go.mod file used to resolve the dependency.
	Manifest string `json:"manifest"`

	// Module names the required module before applying any replacement.
	Module string `json:"module"`

	// Path selects a file or directory within the module. Use "." to list the root.
	Path string `json:"path"`

	// Range optionally restricts the returned file text to an excerpt.
	provider.Range
}

type referenceRequest struct {
	// Manifest identifies the go.mod whose language version selects the release notes.
	Manifest string `json:"manifest"`
}
