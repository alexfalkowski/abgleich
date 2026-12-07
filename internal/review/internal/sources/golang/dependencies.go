package golang

import (
	"archive/zip"
	"fmt"
	"path"
	"unicode/utf8"

	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/go-service/v3/bytes"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/io"
	"github.com/alexfalkowski/go-service/v3/slices"
	"github.com/alexfalkowski/go-service/v3/strings"
)

func (s *session) dependency(ctx context.Context, args dependencyRequest) (string, error) {
	validManifest := path.Base(args.Manifest) == goModFile && io.ValidPath(args.Manifest)
	validPath := io.ValidPath(args.Path) && !strings.Contains(args.Path, "\\")
	if !validManifest || !validPath {
		return strings.Empty, errors.New("review: invalid dependency path")
	}

	ref, err := s.resolveDependency(ctx, args)
	if err != nil {
		return strings.Empty, err
	}

	archive := s.archives[*ref]
	if archive == nil {
		archive, err = s.provider.archive(ctx, ref.module.Path, ref.module.Version, ref.checksum)
		if cause := context.Cause(ctx); cause != nil {
			return strings.Empty, cause
		}
		if err != nil {
			return strings.Empty, errors.New("review: public dependency source unavailable or checksum mismatch")
		}

		s.archives[*ref] = archive
	}

	return s.dependencySource(ctx, archive, ref.module.String(), args.Path, args.Range)
}

func (s *session) dependencySource(ctx context.Context, archive *zip.Reader, key, requested string, lines provider.Range) (string, error) {
	prefix := key + "/"
	var names []string

	for _, file := range archive.File {
		if err := context.Cause(ctx); err != nil {
			return strings.Empty, err
		}

		filename := strings.TrimPrefix(file.Name, prefix)
		if filename == requested {
			return s.dependencyFile(ctx, file, lines)
		}

		if requested == "." || strings.HasPrefix(filename, requested+"/") {
			names = append(names, fmt.Sprintf("%s\t%d bytes", filename, file.UncompressedSize64))
		}
	}

	if len(names) == 0 {
		// The verified archive proves absence; a guessed path is not missing source.
		return strings.Concat("Source not found: ", key, "/", requested), nil
	}

	slices.Sort(names)
	if err := context.Cause(ctx); err != nil {
		return strings.Empty, err
	}

	return strings.Join("\n", names...), nil
}

func (s *session) dependencyFile(ctx context.Context, file *zip.File, lines provider.Range) (string, error) {
	label := file.Name

	reader, err := openArchiveEntry(ctx, file)
	if err != nil {
		if cause := context.Cause(ctx); cause != nil {
			return strings.Empty, cause
		}
		return s.repository.ExternalUnavailable(label), nil
	}
	defer reader.Close()

	content, _, err := io.ReadAll(reader)
	if cause := context.Cause(ctx); cause != nil {
		return strings.Empty, cause
	}
	if err != nil || !utf8.Valid(content) || bytes.ContainsRune(content, 0) {
		return s.repository.ExternalUnavailable(label), nil
	}

	return strings.Concat(
		"Source: ", label, " (reviewed go.sum verified)\n",
		provider.Text(s.repository, label, bytes.String(content), lines),
	), nil
}
