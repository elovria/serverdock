package main

import (
	"context"
	"os"
	"os/signal"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/cli"
)

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	status := cli.Runner{In: os.Stdin, Out: os.Stdout, Err: os.Stderr}.Run(ctx, os.Args[1:])
	cancel()
	os.Exit(status)
}
