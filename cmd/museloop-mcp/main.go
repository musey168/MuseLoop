package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"os/signal"

	"museloop/internal/mcpserver"
)

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	if err := mcpserver.ServeRemoteStdio(ctx); err != nil && !errors.Is(err, context.Canceled) {
		log.Fatal(err)
	}
}

func init() {
	if os.Getenv("MUSELOOP_API_URL") == "" {
		fmt.Fprintln(os.Stderr, "museloop-mcp: set MUSELOOP_API_URL to the running LoopForge server")
	}
}
