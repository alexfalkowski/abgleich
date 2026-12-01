package workflow

import (
	_ "embed"

	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
	"github.com/alexfalkowski/abgleich/internal/review/internal/sources/provider"
	"github.com/alexfalkowski/go-service/v3/strings"
)

//go:embed prompts/common.txt
var commonInstructions string

//go:embed prompts/followup.txt
var followupInstructions string

//go:embed prompts/verification.txt
var verificationInstructions string

func reviewInstructions(feature string, providers []provider.Strategy, followup *history.Followup) string {
	parts := make([]string, 0, 4+len(providers))
	parts = append(parts, feature, commonInstructions)
	if followup != nil {
		parts = append(parts, followupInstructions)
	}
	for _, strategy := range providers {
		parts = append(parts, strategy.Guide())
	}
	if followup.IsVerification() {
		parts = append(parts, verificationInstructions)
	}

	return strings.Join("\n\n", parts...)
}
