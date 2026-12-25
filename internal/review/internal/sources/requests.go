package sources

import (
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/io"
	"github.com/alexfalkowski/go-service/v4/strings"
)

// listSourceFilesRequest decodes the model's literal path filter for repository discovery.
type listSourceFilesRequest struct {
	// Filter matches a literal substring of paths at the reviewed head.
	Filter string `json:"filter"`
}

// readSourcesRequest decodes one or more repository paths for one authorized source lookup.
type readSourcesRequest struct {
	// Paths lists the files and directories requested in a single lookup.
	Paths []string `json:"paths"`
}

// submoduleRequest selects a direct mount and a path within its pinned repository.
type submoduleRequest struct {
	// Submodule is the exact mount path of a direct submodule at the reviewed head.
	Submodule string `json:"submodule"`

	// Path selects a file or directory relative to the mount. Use "." to list the submodule root.
	Path string `json:"path"`
}

func (r submoduleRequest) validate() error {
	validMount := io.ValidPath(r.Submodule) && r.Submodule != "." && !strings.Contains(r.Submodule, "\\")
	validPath := io.ValidPath(r.Path) && !strings.Contains(r.Path, "\\")

	if !validMount || !validPath {
		return errors.New("review: invalid submodule path")
	}

	return nil
}
