package telemetry

import (
	"fmt"

	v1 "github.com/alexfalkowski/abgleich/internal/diagnose/internal/einblick/v1"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/net/http/client"
	"github.com/alexfalkowski/go-service/v3/net/http/content/stream"
	"github.com/alexfalkowski/go-service/v3/net/http/content/unary"
	"github.com/alexfalkowski/go-service/v3/net/http/media"
	"github.com/alexfalkowski/go-service/v3/net/http/rpc"
	"github.com/alexfalkowski/go-service/v3/net/http/status"
	"github.com/alexfalkowski/go-service/v3/net/url"
	"github.com/alexfalkowski/go-service/v3/os"
	"github.com/alexfalkowski/go-service/v3/strings"
	"github.com/alexfalkowski/go-signal/v2"
	"github.com/alexfalkowski/go-sync"
)

const listLogsPath = "/einblick.v1.Service/ListLogs"

var errListLogs = errors.New("telemetry: log request failed")

// ClientParams supplies Einblick's HTTP settings and shared service dependencies.
type ClientParams struct {
	// In marks the injected dependencies.
	signal.In

	// Lifecycle closes idle connections during shutdown.
	Lifecycle signal.Lifecycle

	// Config enables the optional Einblick client.
	Config *Config

	// FS resolves configured TLS sources.
	FS *os.FS

	// Pool supplies reusable buffers for HTTP requests and responses.
	Pool *sync.BufferPool

	// Unary handles single-message RPC requests and responses.
	Unary *unary.Content

	// Stream supplies the HTTP client's streaming codecs.
	Stream *stream.Content
}

// NewClient prepares the HTTP connection pool without contacting Einblick. A nil config disables the client.
func NewClient(params ClientParams) (*Client, error) {
	cfg := params.Config
	if cfg == nil {
		return nil, nil
	}
	if cfg.Client == nil || cfg.Client.Timeout < 0 {
		return nil, errors.New("telemetry: invalid client settings")
	}

	endpoint, err := url.ParseSecureURL(cfg.Client.Endpoint)
	if err != nil {
		return nil, errors.New("telemetry: invalid client endpoint")
	}

	transport, err := newTransport(params)
	if err != nil {
		return nil, errors.New("telemetry: could not configure HTTP client")
	}

	httpClient := client.NewClient(params.Unary, params.Stream, params.Pool,
		client.WithRoundTripper(transport),
		client.WithRedirect(client.RedirectIgnore),
		client.WithTimeout(cfg.Client.Timeout),
	)
	rpcClient := rpc.NewClient(strings.TrimRight(endpoint.String(), "/"), httpClient,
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
	err := c.connection.Post(ctx, listLogsPath, request, response)
	switch {
	case errors.Is(err, context.DeadlineExceeded):
		return nil, errors.New("telemetry: the Einblick lookup timed out")
	case status.IsError(err):
		return nil, fmt.Errorf("%w (HTTP %d)", errListLogs, status.Code(err))
	case err != nil:
		return nil, errors.New("telemetry: invalid log response")
	default:
		return response, nil
	}
}
