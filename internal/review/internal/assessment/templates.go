package assessment

import (
	"embed"
	"text/template"

	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/go-service/v3/strings"
)

//go:embed *.tmpl
var reviewFiles embed.FS

var reviewTemplates = template.Must(template.New("review").Funcs(template.FuncMap{
	"markdown":   markdown.Inert,
	"assessment": history.AssessmentLine,
	"lower":      strings.ToLower,
}).ParseFS(reviewFiles, "*.tmpl"))
