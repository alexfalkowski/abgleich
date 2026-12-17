package help

import "github.com/alexfalkowski/abgleich/internal/commands"

// RegisterCommand adds the serial /ab help handler before serving deliveries.
func RegisterCommand(dispatcher *commands.Dispatcher, command *Command) error {
	return dispatcher.RegisterSerial(helpCommand, command)
}
