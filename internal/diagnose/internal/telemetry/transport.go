package telemetry

import (
	"github.com/alexfalkowski/go-service/v3/config/client"
	"github.com/alexfalkowski/go-service/v3/context"
	"github.com/alexfalkowski/go-service/v3/errors"
	"github.com/alexfalkowski/go-service/v3/io"
	"github.com/alexfalkowski/go-service/v3/net/http"
	"github.com/alexfalkowski/go-service/v3/net/http/body"
	"github.com/alexfalkowski/go-service/v3/net/http/status"
	transporthttp "github.com/alexfalkowski/go-service/v3/transport/http"
	"github.com/alexfalkowski/go-service/v3/transport/http/breaker"
	"github.com/alexfalkowski/go-signal/v2"
)

func newTransport(params ClientParams) (*logTransport, error) {
	cfg := params.Config.Client
	tlsConfig, err := client.NewConfig(params.FS, cfg.TLS)
	if err != nil {
		return nil, err
	}

	// The content client adds HTTP instrumentation. Keep the pool for shutdown.
	pool := http.NewTransport(tlsConfig)
	transport, err := transporthttp.NewRoundTripper(
		transporthttp.WithClientRoundTripper(pool),
		transporthttp.WithClientBreaker(breaker.NewConfig(cfg.Breaker)),
	)
	if err != nil {
		return nil, err
	}

	params.Lifecycle.Append(signal.Hook{
		OnStop: func(context.Context) error {
			pool.CloseIdleConnections()
			return nil
		},
	})
	return &logTransport{RoundTripper: transport}, nil
}

type logTransport struct {
	http.RoundTripper
}

// RoundTrip requires a ListLogs response even when the search finds no records.
func (t *logTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	response, err := t.RoundTripper.RoundTrip(req)
	if err != nil {
		return nil, err
	}
	if response.StatusCode != http.StatusOK {
		body.Close(response.Body)
		return nil, status.Error(response.StatusCode, errListLogs.Error())
	}
	response.Body = &logBody{ReadCloser: response.Body}
	return response, nil
}

type logBody struct {
	io.ReadCloser
	received bool
}

// Read rejects an empty body, including chunked responses without a declared length.
// The unary client otherwise skips decoding, leaving a zero-valued page.
func (b *logBody) Read(p []byte) (int, error) {
	n, err := b.ReadCloser.Read(p)
	if n > 0 {
		b.received = true
	}
	if !b.received && errors.Is(err, io.EOF) {
		return 0, io.ErrUnexpectedEOF
	}
	return n, err
}
