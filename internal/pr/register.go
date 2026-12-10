package pr

import "github.com/alexfalkowski/abgleich/internal/github"

// Register installs the pull-request handlers before the worker starts.
// Call it once per dispatcher.
func Register(dispatcher *Dispatcher, service github.Service) {
	dispatcher.Register(Ready, readyHandler(service))
}
