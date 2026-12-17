package commands

import "github.com/alexfalkowski/go-service/v3/errors"

// ErrRegistered rejects duplicate command names during registration.
var ErrRegistered = errors.New("commands: command already registered")

// ErrDeclined requests rejection feedback without failing the webhook delivery.
var ErrDeclined = errors.New("commands: command declined")

// ErrInProgress reports competing work or exhausted delivery or queue capacity.
var ErrInProgress = errors.New("commands: another GitHub command is being processed")

// ErrWriteAccessRequired rejects a command whose author lacks repository write access.
var ErrWriteAccessRequired = errors.New("commands: the comment author needs repository write access")

// ErrPullRequestChanged rejects a command whose target pull request identity or
// head changes during processing.
var ErrPullRequestChanged = errors.New("commands: pull request changed while processing the command")
