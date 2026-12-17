package summarise

import (
	"embed"
	"text/template"

	"github.com/alexfalkowski/abgleich/internal/markdown"
)

//go:embed *.tmpl
var summaryFiles embed.FS

//go:embed prompt.txt
var instructions string

var summaryTemplates = template.Must(template.New("summarise").Funcs(template.FuncMap{"markdown": markdown.Escape}).ParseFS(summaryFiles, "*.tmpl"))
