package release

import (
	"embed"
	"text/template"

	"github.com/alexfalkowski/go-service/v4/time"
)

//go:embed *.tmpl
var releaseFiles embed.FS

//go:embed prompt.txt
var instructions string

var releaseTemplates = template.Must(
	template.New("release").
		Funcs(template.FuncMap{"timestamp": formatTimestamp}).
		ParseFS(releaseFiles, "*.tmpl"),
)

func formatTimestamp(value time.Time) string {
	return value.Format(time.RFC3339)
}
