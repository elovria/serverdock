package cli

import (
	"io"
	"os"

	"golang.org/x/sys/windows"
)

// Windows reads the screen buffer from stdout, not the console input handle.
func terminalOutput(out io.Writer, input int) (int, func()) {
	if f, ok := out.(*os.File); ok {
		h := windows.Handle(f.Fd())
		var before uint32
		if windows.GetConsoleMode(h, &before) == nil &&
			windows.SetConsoleMode(h, before|windows.ENABLE_PROCESSED_OUTPUT|windows.ENABLE_VIRTUAL_TERMINAL_PROCESSING) == nil {
			return int(h), func() { _ = windows.SetConsoleMode(h, before) }
		}
	}
	return input, func() {}
}
