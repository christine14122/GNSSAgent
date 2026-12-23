SHELL := /bin/sh

ifneq ($(words $(MAKEFILE_LIST)),1)
$(error Makefile paths do not support whitespace)
endif
MAKEFILE_PATH := $(lastword $(MAKEFILE_LIST))
ifeq ($(filter /%,$(MAKEFILE_PATH)),)
ifneq ($(words $(CURDIR)),1)
$(error Makefile paths do not support whitespace)
endif
endif

MAKE_DIR := $(dir $(abspath $(MAKEFILE_PATH)))
PROJECT_ROOT := $(abspath $(MAKE_DIR)/../..)
COMPILER_DIR := $(PROJECT_ROOT)/res
DIST_DIR := $(PROJECT_ROOT)/release
MAIN_PACKAGE := ./cmd/gnssagent
BUILD_FLAGS := -trimpath -buildvcs=false
LINK_FLAGS := -s -w
OPT_GO_ROOT ?= /opt/go
SYSTEM_GO ?= $(shell if command -v go >/dev/null 2>&1; then command -v go; elif [ -x "$(OPT_GO_ROOT)/bin/go" ] && [ -f "$(OPT_GO_ROOT)/src/errors/errors.go" ]; then printf '%s\n' "$(OPT_GO_ROOT)/bin/go"; fi)
MAKE_RUNNER := $(MAKE)

GO126_ARCHIVE := $(COMPILER_DIR)/go1.26.4.linux-amd64.tar.gz
GO126_SHA256 := 1153d3d50e0ac764b447adfe05c2bcf08e889d42a02e0fe0259bd47f6733ad7f
GO126_ROOT := $(COMPILER_DIR)/.go1.26.4-linux-amd64
GO126 := $(GO126_ROOT)/bin/go
GO126_SENTINEL := $(GO126_ROOT)/src/errors/errors.go
GO126_STAMP := $(GO126_ROOT)/.complete

GO123_ARCHIVE := $(COMPILER_DIR)/go1.23.12.linux-amd64.tar.gz
GO123_SHA256 := d3847fef834e9db11bf64e3fb34db9c04db14e068eeb064f49af747010454f90
GO123_ROOT := $(COMPILER_DIR)/.go1.23.12-linux-amd64
GO123 := $(GO123_ROOT)/bin/go
GO123_SENTINEL := $(GO123_ROOT)/src/errors/errors.go
GO123_STAMP := $(GO123_ROOT)/.complete

define RUN_WITH_GO126_ONCE
	@system_go="$(SYSTEM_GO)"; \
	if [ -n "$$system_go" ]; then \
		version="$$("$$system_go" version 2>&1)" || version="unavailable"; \
		echo "Using system Go: $$system_go ($$version)"; \
		cd "$(PROJECT_ROOT)" && GOTOOLCHAIN=local $(1) "$$system_go" $(2); \
		exit $$?; \
	else \
		echo "System Go not found; using bundled Go 1.26.4"; \
	fi; \
	"$(MAKE_RUNNER)" --no-print-directory -f "$(MAKE_DIR)/makefile" go126 || exit $$?; \
	if cd "$(PROJECT_ROOT)" && GOTOOLCHAIN=local GOROOT="$(GO126_ROOT)" $(1) "$(GO126)" $(2); then \
		exit 0; \
	else \
		status=$$?; \
		echo "Bundled Go 1.26.4 command failed" >&2; \
		exit $$status; \
	fi
endef

define RUN_HF_ONCE
	@system_go="$(SYSTEM_GO)"; \
	version=""; \
	if [ -n "$$system_go" ]; then version="$$("$$system_go" version 2>&1)" || version="unavailable"; fi; \
	if [ "$$version" = "go version go1.23.12 linux/amd64" ]; then \
		echo "Using system Go for HF: $$system_go ($$version)"; \
		cd "$(PROJECT_ROOT)" && GOTOOLCHAIN=local CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 \
			"$$system_go" build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=hf" \
			-o "$(DIST_DIR)/GNSSAgent-HF" $(MAIN_PACKAGE); \
	else \
		if [ -n "$$system_go" ]; then \
			echo "System Go is not go1.23.12 linux/amd64 ($$version); using bundled Go 1.23.12"; \
		else \
			echo "System Go not found; using bundled Go 1.23.12"; \
		fi; \
		"$(MAKE_RUNNER)" --no-print-directory -f "$(MAKE_DIR)/makefile" go123 || exit $$?; \
		cd "$(PROJECT_ROOT)" && GOTOOLCHAIN=local GOROOT="$(GO123_ROOT)" CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 \
			"$(GO123)" build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=hf" \
			-o "$(DIST_DIR)/GNSSAgent-HF" $(MAIN_PACKAGE); \
	fi
endef

.DEFAULT_GOAL := all
.PHONY: all test build ccu hf multiband-radio multiband-handheld small-radio go126 go123 clean install

all: test

	$(MAKE) --no-print-directory -f "$(MAKE_DIR)/makefile" build

test:

	$(call RUN_WITH_GO126_ONCE,,test ./...)

build: ccu multiband-radio multiband-handheld small-radio hf

ccu:
	sh "$(PROJECT_ROOT)/build/ccu_package.sh" prepare
	$(call RUN_WITH_GO126_ONCE,CGO_ENABLED=0 GOOS=linux GOARCH=amd64,build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=ccu" -o "$(PROJECT_ROOT)/bin/linux_x64/GNSSAgent-CCU" $(MAIN_PACKAGE))
	sh "$(PROJECT_ROOT)/build/ccu_package.sh" finish

multiband-radio: | $(DIST_DIR)

	$(call RUN_WITH_GO126_ONCE,CGO_ENABLED=0 GOOS=linux GOARCH=arm64 GOARM64=v8.0,build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=multiband-radio" -o "$(DIST_DIR)/GNSSAgent-MultibandRadio" $(MAIN_PACKAGE))

multiband-handheld: | $(DIST_DIR)

	$(call RUN_WITH_GO126_ONCE,CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7,build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=multiband-handheld" -o "$(DIST_DIR)/GNSSAgent-MultibandHandheld" $(MAIN_PACKAGE))

small-radio: | $(DIST_DIR)

	$(call RUN_WITH_GO126_ONCE,CGO_ENABLED=0 GOOS=linux GOARCH=mipsle GOMIPS=hardfloat,build $(BUILD_FLAGS) -ldflags "$(LINK_FLAGS) -X gnssagent/internal/buildinfo.Target=small-radio" -o "$(DIST_DIR)/GNSSAgent-SmallRadio" $(MAIN_PACKAGE))

hf: | $(DIST_DIR)

	$(RUN_HF_ONCE)

$(DIST_DIR):

	mkdir -p "$(DIST_DIR)"

go126:

	test -f "$(GO126_ARCHIVE)"

	printf '%s  %s\n' "$(GO126_SHA256)" "$(GO126_ARCHIVE)" | sha256sum -c -

	@command -v flock >/dev/null 2>&1 || { echo "flock is required to prepare Go 1.26.4" >&2; exit 1; }; mkdir -p "$(GO126_ROOT)" || { echo "Unable to create Go 1.26.4 toolchain directory" >&2; exit 1; }; exec 9>"$(GO126_ROOT)/.prepare.lock" || { echo "Unable to open Go 1.26.4 toolchain lock" >&2; exit 1; }; flock 9 || { echo "Unable to acquire Go 1.26.4 toolchain lock" >&2; exit 1; }; if [ ! -f "$(GO126_STAMP)" ] || [ ! -x "$(GO126)" ] || [ ! -f "$(GO126_SENTINEL)" ]; then rm -f "$(GO126_STAMP)"; tar -xzf "$(GO126_ARCHIVE)" -C "$(GO126_ROOT)" --strip-components=1 || exit 1; fi; version="$$("$(GO126)" version)" || { echo "Unable to run Go 1.26.4 executable: $(GO126)" >&2; rm -f "$(GO126_STAMP)"; exit 1; }; if [ "$$version" != "go version go1.26.4 linux/amd64" ]; then echo "Expected go version go1.26.4 linux/amd64, got: $$version ($(GO126))" >&2; rm -f "$(GO126_STAMP)"; exit 1; fi; touch "$(GO126_STAMP)"

go123:

	test -f "$(GO123_ARCHIVE)"

	printf '%s  %s\n' "$(GO123_SHA256)" "$(GO123_ARCHIVE)" | sha256sum -c -

	@command -v flock >/dev/null 2>&1 || { echo "flock is required to prepare Go 1.23.12" >&2; exit 1; }; mkdir -p "$(GO123_ROOT)" || { echo "Unable to create Go 1.23.12 toolchain directory" >&2; exit 1; }; exec 9>"$(GO123_ROOT)/.prepare.lock" || { echo "Unable to open Go 1.23.12 toolchain lock" >&2; exit 1; }; flock 9 || { echo "Unable to acquire Go 1.23.12 toolchain lock" >&2; exit 1; }; if [ ! -f "$(GO123_STAMP)" ] || [ ! -x "$(GO123)" ] || [ ! -f "$(GO123_SENTINEL)" ]; then rm -f "$(GO123_STAMP)"; tar -xzf "$(GO123_ARCHIVE)" -C "$(GO123_ROOT)" --strip-components=1 || exit 1; fi; version="$$("$(GO123)" version)" || { echo "Unable to run Go 1.23.12 executable: $(GO123)" >&2; rm -f "$(GO123_STAMP)"; exit 1; }; if [ "$$version" != "go version go1.23.12 linux/amd64" ]; then echo "Expected go version go1.23.12 linux/amd64, got: $$version ($(GO123))" >&2; rm -f "$(GO123_STAMP)"; exit 1; fi; touch "$(GO123_STAMP)"

install:

clean:

	sh "$(PROJECT_ROOT)/build/ccu_package.sh" clean

	rm -f "$(DIST_DIR)/GNSSAgent-MultibandRadio"

	rm -f "$(DIST_DIR)/GNSSAgent-MultibandHandheld"

	rm -f "$(DIST_DIR)/GNSSAgent-SmallRadio"

	rm -f "$(DIST_DIR)/GNSSAgent-HF"
