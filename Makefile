# gg — development, install and acceptance tasks.
# Requires Go 1.23+ (the go.mod directive) and git.

BINARY := gg
PKG    := .
BINDIR ?= $(HOME)/.local/bin
# Same pattern the other repos use: the toolchain comes from the project, so a
# per-directory .mise.toml wins over whatever the shell put first in PATH.
GO_BIN ?= $(shell mise which go 2>/dev/null || command -v go)
GO     ?= env -u GOROOT $(GO_BIN)
GOLANGCI_LINT_VERSION := v2.15.0
MUTATE_BASE ?= main
COVER_PROFILE ?= coverage.out

.DEFAULT_GOAL := help
.PHONY: help build install uninstall test fmt fmt-check vet lint lint-strict check smoke pre-push hooks init watch-ci coverage coverage-check clean

help: ## Shows the available tasks
	@grep -E '^[a-zA-Z-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

build: ## Builds the binary in ./bin/gg
	@mkdir -p bin
	$(GO) build -o bin/$(BINARY) $(PKG)

install: build ## Installs bin/gg into $(BINDIR)
	@mkdir -p "$(BINDIR)"
	install -m 0755 bin/$(BINARY) "$(BINDIR)/$(BINARY)"
	@echo "installed: $(BINDIR)/$(BINARY)"

uninstall: ## Removes the installed binary
	rm -f "$(BINDIR)/$(BINARY)"

test: ## Full runner: build + vet + gofmt + the suite with -race
	$(GO) build ./...
	$(GO) vet ./...
	@out="$$(gofmt -l $$(git ls-files '*.go'))"; if [ -n "$$out" ]; then echo "gofmt pending in:"; echo "$$out"; exit 1; fi
	$(GO) test -race -count=1 ./...

fmt: ## Formats the code
	gofmt -w .

fmt-check: ## Checks gofmt without writing (fails if anything is pending)
	@out="$$(gofmt -l $$(git ls-files '*.go'))"; if [ -n "$$out" ]; then echo "gofmt pending in:"; echo "$$out"; exit 1; fi

vet: ## Analyses the code
	$(GO) vet ./...

# The gate is gofmt + vet: golangci-lint currently reports 8 unchecked error
# returns (errcheck) and 1 staticcheck finding in internal/{hist,oplog,verbs}, and a
# gate that is red the day it is installed is a gate nobody runs. The strict run is
# the debt, named instead of hidden: make lint-strict.
lint: vet fmt-check ## go vet + gofmt (the gate)
	@echo "lint: gofmt + vet ok (strict: make lint-strict)"

lint-strict: lint ## golangci-lint (pinned): the known debt, advisory
	$(GO) run github.com/golangci/golangci-lint/v2/cmd/golangci-lint@$(GOLANGCI_LINT_VERSION) run

# Acceptance stage on the built artifact: the CLI contract, both ways. Never
# compiles anything itself, so CI runs it against the file it just built.
smoke: build ## Runs the acceptance smoke on the built binary
	@scripts/smoke.sh bin/$(BINARY)

check: build lint test smoke ## The local gate equivalent to ci.yml
	@echo "check OK"

# The local mirror of the CI commit stage, in CI order.
pre-push: ## Runs the CI commit stage locally (build, lint, suite, smoke, coverage)
	@echo "==> build"
	@$(GO) build -o bin/$(BINARY) $(PKG)
	@$(GO) build ./...
	@echo "==> vet + gofmt + lint"
	@$(GO) vet ./...
	@out="$$(gofmt -l $$(git ls-files '*.go'))"; if [ -n "$$out" ]; then echo "gofmt pending in:"; echo "$$out"; exit 1; fi
	@echo "==> gofmt + vet only (strict is advisory: make lint-strict)"
	@echo "==> test (race + coverage profile)"
	@$(GO) test -race -count=1 -covermode=atomic -coverprofile=$(COVER_PROFILE) ./...
	@echo "==> acceptance smoke"
	@scripts/smoke.sh bin/$(BINARY)
	@echo "==> coverage gate"
	@scripts/diff-coverage.sh "$(COVER_PROFILE)" "$(MUTATE_BASE)"
	@echo "pre-push green: commit stage + acceptance + coverage"

hooks: ## Enables the versioned git hooks (core.hooksPath=.githooks)
	@git config core.hooksPath .githooks
	@echo "hooks: core.hooksPath=$$(git config --get core.hooksPath)"

init: ## Sets up a fresh clone (hooks + toolchain + tools)
	@scripts/init.sh

watch-ci: ## Waits for the remote CI verdict (make watch-ci ARGS=123)
	@scripts/watch-ci.sh $(ARGS)

coverage: ## Coverage profile of the whole suite
	@$(GO) test -count=1 -covermode=atomic -coverprofile=$(COVER_PROFILE) ./... > /dev/null
	@echo "profile: $(COVER_PROFILE)"

coverage-check: coverage ## Gate: this change's DIFF at 100% (the total is printed, never enforced)
	@scripts/diff-coverage.sh "$(COVER_PROFILE)" "$(MUTATE_BASE)"

clean: ## Removes the build artefacts
	rm -rf bin
