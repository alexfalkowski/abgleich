package generation

import "github.com/alexfalkowski/go-service/v4/strings"

// Effort selects provider effort; the zero value preserves the model default.
type Effort string

// String returns the configured effort, or empty for the model default.
func (e Effort) String() string {
	return string(e)
}

// IsDefined reports whether effort was explicitly selected.
func (e Effort) IsDefined() bool {
	return !strings.IsEmpty(e.String())
}
