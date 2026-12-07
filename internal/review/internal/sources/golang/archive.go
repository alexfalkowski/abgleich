package golang

import (
	"archive/zip"

	"github.com/alexfalkowski/go-service/v3/bytes"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/io"
	"github.com/alexfalkowski/go-service/v3/net/url"
	"github.com/alexfalkowski/go-service/v3/strings"
	"golang.org/x/mod/module"
	"golang.org/x/mod/sumdb/dirhash"
)

func (s *Provider) archive(ctx context.Context, name, version, checksum string) (*zip.Reader, error) {
	escapedName, err := module.EscapePath(name)
	if err != nil {
		return nil, errors.Prefix("review: escape module path", err)
	}

	escapedVersion, err := module.EscapeVersion(version)
	if err != nil {
		return nil, errors.Prefix("review: escape module version", err)
	}

	content, err := s.proxy.read(ctx, strings.Concat("/", escapedName, "/@v/", url.PathEscape(escapedVersion), ".zip"))
	if err != nil {
		return nil, err
	}

	return verifiedArchive(ctx, content, strings.Concat(name, "@", version, "/"), checksum)
}

func verifiedArchive(ctx context.Context, content []byte, prefix, checksum string) (*zip.Reader, error) {
	if err := context.Cause(ctx); err != nil {
		return nil, err
	}

	archive, err := zip.NewReader(bytes.NewReader(content), int64(len(content)))
	if err != nil {
		return nil, errors.Prefix("review: open module archive", err)
	}

	var names []string
	files := make(map[string]*zip.File)
	for _, file := range archive.File {
		if err := context.Cause(ctx); err != nil {
			return nil, err
		}

		valid := file.Mode().IsRegular() && io.ValidPath(file.Name) && strings.HasPrefix(file.Name, prefix)
		if !valid || files[file.Name] != nil {
			return nil, errors.New("review: invalid module archive")
		}

		names = append(names, file.Name)
		files[file.Name] = file
	}

	if err := checkArchiveChecksum(ctx, names, files, checksum); err != nil {
		return nil, err
	}

	return archive, nil
}

func checkArchiveChecksum(ctx context.Context, names []string, files map[string]*zip.File, checksum string) error {
	if err := context.Cause(ctx); err != nil {
		return err
	}

	hash, err := dirhash.Hash1(names, func(name string) (io.ReadCloser, error) {
		return openArchiveEntry(ctx, files[name])
	})
	if cause := context.Cause(ctx); cause != nil {
		return cause
	}
	if err != nil || hash != checksum {
		return errors.New("review: module checksum mismatch")
	}

	return nil
}

func openArchiveEntry(ctx context.Context, file *zip.File) (io.ReadCloser, error) {
	if err := context.Cause(ctx); err != nil {
		return nil, err
	}

	reader, err := file.Open()
	if err != nil {
		return nil, err
	}

	return &archiveEntryReader{ctx: ctx, reader: reader}, nil
}

type archiveEntryReader struct {
	ctx    context.Context
	reader io.ReadCloser
}

func (r *archiveEntryReader) Read(buffer []byte) (int, error) {
	if err := context.Cause(r.ctx); err != nil {
		return 0, err
	}

	n, err := r.reader.Read(buffer)
	if cause := context.Cause(r.ctx); cause != nil {
		return n, cause
	}

	return n, err
}

func (r *archiveEntryReader) Close() error {
	return r.reader.Close()
}
