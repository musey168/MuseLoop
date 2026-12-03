.PHONY: run test build build-chatbot build-gate-mcp coverage coverage-go coverage-chatbot coverage-web coverage-e2e

GOCACHE ?= /tmp/museloop-gocache
# Use the local toolchain; go.mod requires go >= 1.26.11.

run:
	GOCACHE=$(GOCACHE) go run ./cmd/museloop

test:
	GOCACHE=$(GOCACHE) go test -p=16 ./... -count=1 -timeout=4m

# coverage runs the same gates as CI. Needs web/native-chat
# (make build-chatbot). COVERAGE_P lowers Go package parallelism on small hosts.
COVERAGE_P ?= 4

coverage: coverage-go coverage-chatbot coverage-web

coverage-go:
	GOCACHE=$(GOCACHE) GO_TEST_P=$(COVERAGE_P) bash scripts/coverage-go.sh --min 85

coverage-chatbot:
	[ -d chatbot/node_modules/vitest ] || npm --prefix chatbot ci --include=dev --no-audit --no-fund
	npm --prefix chatbot run coverage

coverage-web:
	[ -d webtest/node_modules/c8 ] || npm --prefix webtest ci --include=dev --no-audit --no-fund
	npm --prefix webtest run coverage

# coverage-e2e runs e2e/local.sh all against a throwaway platform and reports
# route coverage plus web/ unit+browser coverage. Not part of CI.
coverage-e2e:
	bash e2e/coverage/report.sh

build: build-chatbot
	mkdir -p bin
	GOCACHE=$(GOCACHE) go build -o bin/museloop ./cmd/museloop
	GOCACHE=$(GOCACHE) go build -o bin/museloop-mcp ./cmd/museloop-mcp
	GOCACHE=$(GOCACHE) go build -o bin/museloop-runner ./cmd/museloop-runner
	$(MAKE) build-gate-mcp

build-chatbot:
	bash scripts/build-chatbot.sh

build-gate-mcp:
	mkdir -p bin
	CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 GOCACHE=$(GOCACHE) go build -o bin/museloop-gate-mcp-darwin-amd64 ./cmd/museloop-gate-mcp
	CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 GOCACHE=$(GOCACHE) go build -o bin/museloop-gate-mcp-darwin-arm64 ./cmd/museloop-gate-mcp
	CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOCACHE=$(GOCACHE) go build -o bin/museloop-gate-mcp-linux-amd64 ./cmd/museloop-gate-mcp
	CGO_ENABLED=0 GOOS=linux GOARCH=arm64 GOCACHE=$(GOCACHE) go build -o bin/museloop-gate-mcp-linux-arm64 ./cmd/museloop-gate-mcp
