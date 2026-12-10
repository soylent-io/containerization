# Copyright © 2025-2026 Apple Inc. and the Containerization project authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#   https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

KSOURCE ?= https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.18.67.tar.xz
KIMAGE ?= kernel-build:0.1
MAKEFILE_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
GIT_VERSION := $(shell git -C $(MAKEFILE_DIR) rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
TARGET_ARCH ?=

# Resolve the effective target arch (TARGET_ARCH override, else host).
EFFECTIVE_ARCH := $(if $(TARGET_ARCH),$(TARGET_ARCH),$(shell uname -m))
ifneq (,$(filter $(EFFECTIVE_ARCH),aarch64))
EFFECTIVE_ARCH := arm64
endif
ifneq (,$(filter $(EFFECTIVE_ARCH),amd64))
EFFECTIVE_ARCH := x86_64
endif

# Compressed (vmlinuz) for x86_64 bzImage; uncompressed (vmlinux) for arm64 Image.
ifeq ($(EFFECTIVE_ARCH),x86_64)
KERNEL_OUTPUT := vmlinuz-x86_64
else
KERNEL_OUTPUT := vmlinux-arm64
endif

BIN_DIR := $(abspath $(MAKEFILE_DIR)/../bin)

.DEFAULT_GOAL := all

.PHONY: all
all: kernel-build-image
all: kernel-build
all: kernel-install

# LINUX_RUNNER picks where the build runs (see README.x86_64.md at the repo root):
#   docker    (default) the build image under Docker
#   acola     a remote Linux host through acola (ACOLA_HOST); the source is
#             downloaded there, and the build tree stays there
#   container the build image under apple/container
LINUX_RUNNER ?= docker
ACOLA_HOST ?=
ACOLA_KBUILD_ROOT ?= \$$HOME/.cache/containerization-kbuild

.PHONY: kernel-build-image
kernel-build-image:
ifneq ($(LINUX_RUNNER),acola)
	$(if $(filter container,$(LINUX_RUNNER)),container,docker) build $(MAKEFILE_DIR)/image -f $(MAKEFILE_DIR)/image/Dockerfile -t ${KIMAGE}
endif

.PHONY: kernel-build
kernel-build:
ifeq ($(LINUX_RUNNER),acola)
	@if [ -z "$(ACOLA_HOST)" ]; then echo "Error: set ACOLA_HOST to the acola build host"; exit 1; fi
	cd $(MAKEFILE_DIR) && acola $(ACOLA_HOST) -- bash -c "set -e; \
		src=$(ACOLA_KBUILD_ROOT)/$(notdir $(KSOURCE)); mkdir -p $(ACOLA_KBUILD_ROOT); \
		[ -f \$$src ] || { curl -fSsL -o \$$src.tmp $(KSOURCE) && mv \$$src.tmp \$$src; }; \
		KERNEL_DIR=\$$PWD KBUILD_DIR=$(ACOLA_KBUILD_ROOT)/tree KERNEL_SOURCE=\$$src \
		LOCALVERSION=-cz-$(GIT_VERSION) TARGET_ARCH=$(EFFECTIVE_ARCH) ./build.sh"
else
ifeq (,$(wildcard $(MAKEFILE_DIR)/source.tar.xz))
	curl -fSsL -o $(MAKEFILE_DIR)/source.tar.xz.tmp ${KSOURCE} && mv $(MAKEFILE_DIR)/source.tar.xz.tmp $(MAKEFILE_DIR)/source.tar.xz
endif
ifeq ($(LINUX_RUNNER),docker)
	docker run --rm \
		-v $(MAKEFILE_DIR):/kernel \
		--env LOCALVERSION=-cz-${GIT_VERSION} \
		--env TARGET_ARCH=$(EFFECTIVE_ARCH) \
		-w /kernel \
		${KIMAGE} \
		/bin/bash -c "./build.sh"
else
	container run \
		--cpus 8 \
		--rm \
		--memory 16g \
		-v $(MAKEFILE_DIR):/kernel \
		--env LOCALVERSION=-cz-${GIT_VERSION} \
		--env TARGET_ARCH=$(EFFECTIVE_ARCH) \
		--cwd /kernel \
		${KIMAGE} \
		/bin/bash -c "./build.sh"
endif
endif

.PHONY: kernel-install
kernel-install:
	@mkdir -p $(BIN_DIR)
	@cp -L $(MAKEFILE_DIR)/$(KERNEL_OUTPUT) $(BIN_DIR)/$(KERNEL_OUTPUT)
	@echo "Installed $(KERNEL_OUTPUT) -> $(BIN_DIR)/$(KERNEL_OUTPUT)"

.PHONY: x86_64
x86_64:
	$(MAKE) all TARGET_ARCH=x86_64
