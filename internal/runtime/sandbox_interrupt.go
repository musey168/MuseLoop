package runtime

import (
	"context"
	"errors"
	"strings"
)

// IsSandboxInterrupt reports deploy/restart teardown: context cancel or a
// SIGTERM'd helper. These must park the node for resume instead of consuming
// MaxAttempts.
func IsSandboxInterrupt(err error) bool {
	if err == nil {
		return false
	}
	if errors.Is(err, context.Canceled) {
		return true
	}
	msg := strings.ToLower(err.Error())
	return strings.Contains(msg, "context canceled") ||
		strings.Contains(msg, "signal: killed") ||
		strings.Contains(msg, "signal: terminated")
}
