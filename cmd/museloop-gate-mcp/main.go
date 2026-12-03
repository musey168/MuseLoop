package main

import (
	"log"
	"os"

	"museloop/internal/gatemcp"
)

func main() {
	if err := gatemcp.Run(os.Stdin, os.Stdout, os.Getenv("MUSELOOP_GATE_RESULT_PATH")); err != nil {
		log.Fatal(err)
	}
}
