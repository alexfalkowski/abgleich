package telemetry

import (
	"fmt"

	v1 "github.com/alexfalkowski/abgleich/internal/diagnose/internal/einblick/v1"
	"github.com/alexfalkowski/go-service/v4/context"
	"github.com/alexfalkowski/go-service/v4/errors"
	"github.com/alexfalkowski/go-service/v4/id"
	"github.com/alexfalkowski/go-service/v4/net/http"
	"github.com/alexfalkowski/go-service/v4/net/http/content"
	"github.com/alexfalkowski/go-service/v4/net/http/media"
	"github.com/alexfalkowski/go-service/v4/net/http/rpc"
	"github.com/alexfalkowski/go-service/v4/net/http/status"
	"github.com/alexfalkowski/go-service/v4/net/url"
	"github.com/alexfalkowski/go-service/v4/os"
	"github.com/alexfalkowski/go-service/v4/strings"
	"github.com/alexfalkowski/go-service/v4/transport/auth"
	transporthttp "github.com/alexfalkowski/go-service/v4/transport/http"
	"github.com/alexfalkowski/go-service/v4/transport/http/breaker"
	"github.com/alexfalkowski/go-service/v4/transport/token"
	"github.com/alexfalkowski/go-signal/v2"
)

// ErrListLogs is wrapped by [Client.ListLogs] when the request fails with an HTTP status error.
var ErrListLogs = errors.New("telemetry: log request failed")

// ClientParams supplies Einblick's HTTP settings and shared service dependencies.
type ClientParams struct {
	// In marks the injected dependencies.
	signal.In

	// Lifecycle closes idle connections during shutdown.
	Lifecycle signal.Lifecycle

	// ID supplies the service's ID generator to go-service. Opaque bearers need no new ID.
	ID id.Generator

	// Config enables the optional Einblick client.
	Config *Config

	// FS resolves the bearer and TLS sources.
	FS *os.FS

	// Content supplies the shared HTTP codecs for RPC requests and responses.
	Content *content.Content
}

// NewClient validates the required opaque bearer without contacting Einblick.
// A nil config disables the client.
func NewClient(params ClientParams) (*Client, error) {
	if params.Config == nil {
		return nil, nil
	}
	cfg := params.Config.Client
	if cfg == nil {
		return nil, errors.New("telemetry: invalid client settings")
	}
	endpoint, err := url.ParseSecureURL(cfg.Endpoint)
	if err != nil {
		return nil, errors.Prefix("telemetry: Einblick endpoint", err)
	}

	credentials := cfg.Token
	if credentials == nil || credentials.Opaque == nil {
		return nil, errors.New("telemetry: Einblick requires an opaque bearer token")
	}
	if _, err := credentials.Opaque.GetBearer(params.FS); err != nil {
		return nil, errors.New("telemetry: Einblick bearer token unavailable or invalid")
	}

	generator := token.NewToken(credentials, auth.Opaque, params.FS, params.ID, strings.Empty)
	connection, err := transporthttp.NewClient(
		transporthttp.WithClientLifecycle(params.Lifecycle),
		transporthttp.WithClientFS(params.FS),
		transporthttp.WithClientTLS(cfg.TLS),
		transporthttp.WithClientTimeout(cfg.Timeout),
		transporthttp.WithClientBreaker(breaker.NewConfig(cfg.Breaker)),
		transporthttp.WithClientRedirect(http.IgnoreRedirect),
		transporthttp.WithClientTokenGenerator(strings.Empty, generator),
	)
	if err != nil {
		return nil, errors.New("telemetry: could not configure HTTP client")
	}

	rpcClient := rpc.NewClient(strings.TrimRight(endpoint.String(), "/"), connection, params.Content,
		rpc.WithClientContentType(media.ProtobufJSON),
		rpc.WithClientAccept(media.ProtobufJSON),
	)
	return &Client{connection: rpcClient}, nil
}

// Client calls Einblick through its own outbound connection pool.
type Client struct {
	connection *rpc.Client
}

// ListLogs returns a single page from the Einblick ListLogs RPC.
func (c *Client) ListLogs(ctx context.Context, request *v1.ListLogsRequest) (*v1.ListLogsResponse, error) {
	response := &v1.ListLogsResponse{}
	err := c.connection.Post(ctx, "/einblick.v1.Service/ListLogs", request, response)
	switch {
	case errors.Is(err, context.DeadlineExceeded):
		return nil, errors.New("telemetry: the Einblick lookup timed out")
	case status.IsError(err):
		return nil, fmt.Errorf("%w (HTTP %d)", ErrListLogs, status.Code(err))
	case err != nil:
		return nil, errors.New("telemetry: invalid log response")
	default:
		return response, nil
	}
}
