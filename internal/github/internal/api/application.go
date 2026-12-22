package api

import (
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/url"
	"github.com/bradleyfalzon/ghinstallation/v2"
	"github.com/google/go-github/v93/github"
)

// The App signs both installation checks and installation token requests.
func newApplication(shared *http.Client, params ClientParams) (*github.Client, *ghinstallation.AppsTransport, error) {
	endpoint, err := url.ParseSecureURL(params.Config.Endpoint)
	if err != nil {
		return nil, nil, errors.Prefix("github.client", err)
	}

	auth, err := ghinstallation.NewAppsTransport(shared.Transport, params.AppID, params.Key)
	if err != nil {
		return nil, nil, err
	}
	auth.BaseURL = endpoint.String()

	application, err := github.NewClient(
		github.WithHTTPClient(shared),
		github.WithTransport(auth),
		github.WithURLs(&auth.BaseURL, &auth.BaseURL),
	)
	return application, auth, err
}
