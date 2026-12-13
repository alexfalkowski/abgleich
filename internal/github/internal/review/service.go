package review

import "github.com/alexfalkowski/abgleich/internal/github/internal/api"

// Service uses the shared installation client to authenticate and maintain native reviews.
type Service struct {
	client *api.Client
}

// NewService constructs native review access through the GitHub API client.
func NewService(client *api.Client) *Service {
	return &Service{client: client}
}
