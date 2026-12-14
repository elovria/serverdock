//go:build !windows

package cli

import "io"

func terminalOutput(_ io.Writer, fd int) (int, func()) { return fd, func() {} }
