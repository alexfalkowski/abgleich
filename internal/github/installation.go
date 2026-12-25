package github

import (
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/strings"
)

// ValidateInstallation rejects an installation for another App or account and
// suspended installations. Each sweep, event check, and comment command checks fresh state.
func (s *service) ValidateInstallation(ctx context.Context) error {
	installation, _, err := s.client.Application().Apps.GetInstallation(ctx, s.config.App.InstallationID)
	if err != nil {
		return errors.Prefix("github: installation", err)
	}

	sameInstallation := installation.GetID() == s.config.App.InstallationID
	sameApp := installation.GetAppID() == s.config.App.ID
	sameOwner := strings.ToLower(installation.GetAccount().GetLogin()) == strings.ToLower(s.config.Owner)
	suspended := installation != nil && installation.SuspendedAt != nil

	if !sameInstallation || !sameApp || !sameOwner || suspended {
		return errors.New("github: installation does not match the configured app and owner or is suspended")
	}

	return nil
}
