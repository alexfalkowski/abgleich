package http

import (
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/transport/auth"
)

// Register exposes the webhook only when configured. GitHub signatures protect
// the route, which bypasses the service's transport token authentication.
func Register(router *http.Router, handler *Handler) {
	if handler != nil {
		router.HandleRoute("POST /webhooks/github", handler, http.WithRouteAuth(auth.None))
	}
}
