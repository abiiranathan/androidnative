# Android native test project -- developer entry points.
#
# The Gradle wrapper is the primary build. `make apk-raw` is a dependency-free
# fallback that uses the SDK command-line tools directly.

SHELL := /bin/bash
.DEFAULT_GOAL := help

# Several targets rely on prerequisite order (e.g. `install: require-device
# apk`), which `make -j` does not guarantee. Gradle parallelises internally, so
# serialising make itself costs nothing.
.NOTPARALLEL:

ROOT        := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ENV_RUN     := $(ROOT)/scripts/env-run.sh
GRADLE      := $(ROOT)/gradlew
CC          ?= cc
# libFuzzer needs LLVM clang. Apple's clang does not ship it: on macOS use
# Homebrew's, e.g. `make fuzz CLANG=$(brew --prefix llvm)/bin/clang`.
CLANG       ?= clang
FUZZ_TIME   ?= 30
APP_ID      := $(shell sed -n 's/^android\.applicationId=//p' "$(ROOT)/gradle.properties" | tail -n 1)
ifeq ($(strip $(APP_ID)),)
APP_ID      := com.example.nativeapp
endif
APK_DEBUG   := $(ROOT)/app/build/outputs/apk/debug/app-debug.apk
APK_INFO    := $(ROOT)/scripts/apk-info.sh

# Arguments passed to Gradle. Deliberately NOT called GRADLE_OPTS: gradlew
# reads that environment variable as *JVM* options, and make exports variables
# set in the environment or on its command line to every recipe, so a value
# like `--console=plain` would crash the wrapper's JVM at start-up.
GRADLE_ARGS ?= --console=plain

.PHONY: help bootstrap doctor wrapper wrapper-force wrapper-checksum local-properties \
		test test-sanitize unit-test apk apk-raw apk-info ide release bundle \
		install install-raw run run-raw \
		log devices require-device connected-test uninstall clean dist distclean \
		check check-symbols check-docs fuzz lint all

help: ## Show this help
	@echo "Targets:"
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_.-]+:.*## / {printf "  %-18s %s\n", $$1, $$2}' \
		"$(lastword $(MAKEFILE_LIST))"
	@echo
	@echo "Typical flow:"
	@echo "  make bootstrap     # once: install SDK/NDK/CMake + gradlew"
	@echo "  make doctor        # verify the toolchain"
	@echo "  make test          # host C unit tests (no device needed)"
	@echo "  make unit-test     # JVM/Kotlin unit tests (no device needed)"
	@echo "  make apk           # debug APK via Gradle"
	@echo "  make install       # install on the connected device"
	@echo "  make run           # build, install and launch"

bootstrap: ## Install SDK packages and generate the Gradle wrapper
	@"$(ROOT)/bootstrap.sh"

doctor: ## Check JDK, SDK, NDK, CMake, adb and the Gradle wrapper
	@"$(ROOT)/scripts/doctor.sh"

wrapper: ## Generate gradlew (one-time; needs a system Gradle)
	@"$(ROOT)/scripts/generate-wrapper.sh"

wrapper-force: ## Regenerate gradlew even if it already exists
	@"$(ROOT)/scripts/generate-wrapper.sh" --force

wrapper-checksum: ## Pin the Gradle distribution SHA-256 in the wrapper properties
	@"$(ROOT)/scripts/pin-wrapper-checksum.sh"

local-properties: ## Create local.properties from ANDROID_HOME when missing
	@"$(ROOT)/scripts/ensure-local-properties.sh"

test: ## Build and run the host-side C unit tests
	@mkdir -p "$(ROOT)/build/host"
	@"$(ENV_RUN)" $(CC) -std=c11 -O0 -g -Wall -Wextra -Werror \
		-I"$(ROOT)/app/src/main/cpp" \
		"$(ROOT)/tests/test_core.c" "$(ROOT)/app/src/main/cpp/core.c" \
		-o "$(ROOT)/build/host/test_core"
	@"$(ROOT)/build/host/test_core"

test-sanitize: ## Run host tests with ASan + UBSan
	@mkdir -p "$(ROOT)/build/host"
	@"$(ENV_RUN)" $(CC) -std=c11 -O1 -g -Wall -Wextra -Werror \
		-fsanitize=address,undefined -fno-omit-frame-pointer \
		-I"$(ROOT)/app/src/main/cpp" \
		"$(ROOT)/tests/test_core.c" "$(ROOT)/app/src/main/cpp/core.c" \
		-o "$(ROOT)/build/host/test_core_sanitize"
	@"$(ROOT)/build/host/test_core_sanitize"

fuzz: ## Fuzz the C core with libFuzzer for FUZZ_TIME seconds (needs LLVM clang)
	@mkdir -p "$(ROOT)/build/host/fuzz-corpus"
	@"$(ENV_RUN)" $(CLANG) -std=c11 -O1 -g -Wall -Wextra -Werror \
		-fsanitize=fuzzer,address,undefined -fno-omit-frame-pointer \
		-I"$(ROOT)/app/src/main/cpp" \
		"$(ROOT)/tests/fuzz_core.c" "$(ROOT)/app/src/main/cpp/core.c" \
		-o "$(ROOT)/build/host/fuzz_core"
	@"$(ROOT)/build/host/fuzz_core" -max_total_time=$(FUZZ_TIME) \
		-artifact_prefix="$(ROOT)/build/host/" "$(ROOT)/build/host/fuzz-corpus"

check-symbols: ## Fail if the raw-build .so exports anything but JNI entry points
	@"$(ROOT)/build.sh" symbols

check-docs: ## Fail if version numbers in the docs drift from gradle.properties
	@"$(ROOT)/scripts/check-docs.sh"

unit-test: local-properties $(GRADLE) ## Run JVM/Kotlin unit tests
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:testDebugUnitTest

$(GRADLE):
	@"$(ROOT)/scripts/generate-wrapper.sh"

apk: local-properties $(GRADLE) ## Build the debug APK with Gradle
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:assembleDebug
	@echo "APK: $(APK_DEBUG)"

apk-raw: ## Build the debug APK without Gradle (SDK command-line tools only)
	@"$(ROOT)/build.sh" build

apk-info: apk ## Show APK SDK/ABI/signature details and check the connected device
	@"$(APK_INFO)" "$(APK_DEBUG)"

ide: local-properties $(GRADLE) ## Restore IDE metadata/JARs and print a JDK for the Java server
	@"$(ROOT)/scripts/ensure-buildship-metadata.sh"
	@printf 'Java Gradle JDK: '; "$(ROOT)/scripts/ensure-ide-jdk.sh"
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:generateDebugRFile :app:bundleDebugClassesToCompileJar

release: local-properties $(GRADLE) ## Build a release APK (signed with the debug key locally)
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:assembleRelease
	@echo "APK: $(ROOT)/app/build/outputs/apk/release/app-release.apk"

# Unlike `release`, a Play bundle must never fall back to the shared debug key
# (see the signingConfig fallback in CUSTOMIZING.md), so refuse to build one
# when no upload key is configured.
bundle: local-properties $(GRADLE) ## Build a release App Bundle for Play (needs keystore.properties)
	@test -f "$(ROOT)/keystore.properties" || { \
		echo "error: keystore.properties not found; refusing to build a Play bundle" >&2; \
		echo "       that would be signed with the debug key. See CUSTOMIZING.md section 5." >&2; \
		exit 1; }
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:bundleRelease
	@echo "AAB: $(ROOT)/app/build/outputs/bundle/release/app-release.aab"

require-device: ## Fail unless an adb device is attached
	@"$(ROOT)/scripts/require-device.sh"

devices: ## List connected devices
	@"$(ENV_RUN)" adb devices -l

install: require-device apk ## Install the debug APK on the connected device
	@"$(APK_INFO)" "$(APK_DEBUG)" --require-device
	@"$(ENV_RUN)" adb install -r --no-streaming "$(APK_DEBUG)"

run: require-device install ## Build, install and launch on the connected device
	@"$(ENV_RUN)" adb shell am start -W -n "$(APP_ID)/.MainActivity"

install-raw: ## Install the fallback APK (builds it if missing)
	@"$(ROOT)/build.sh" install

run-raw: ## Same as `run`, using the Gradle-free build
	@"$(ROOT)/build.sh" run

log: ## Stream app + crash logs from the device
	@"$(ENV_RUN)" adb logcat -s NativeApp:V AndroidRuntime:E

# connectedDebugAndroidTest assembles the debug and test APKs itself, so no
# separate `apk` prerequisite is needed.
connected-test: require-device ## Run instrumentation tests on a device
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:connectedDebugAndroidTest

uninstall: require-device ## Remove the app from the device
	@"$(ENV_RUN)" adb uninstall $(APP_ID)

clean: ## Remove build outputs (keeps caches and the wrapper)
	@rm -rf "$(ROOT)/build" "$(ROOT)/app/build" "$(ROOT)/app/bin" "$(ROOT)/app/.cxx"
	@echo "cleaned build outputs"
	@echo "run 'make ide' to restore the Java language server classpath"

distclean: clean ## Also remove caches, local.properties, IDE files and dist/
	@rm -rf "$(ROOT)/.gradle" "$(ROOT)/.idea" "$(ROOT)/local.properties" "$(ROOT)/dist" \
		"$(ROOT)/.classpath" "$(ROOT)/.project" "$(ROOT)/.settings" \
		"$(ROOT)/app/.classpath" "$(ROOT)/app/.project" "$(ROOT)/app/.settings" \
		"$(ROOT)/app/factorypath"
	@find "$(ROOT)" -name '*.iml' -delete
	@echo "removed caches and local configuration"

dist: ## Create a clean source archive for sharing (dist/*.tar.gz)
	@"$(ROOT)/scripts/package-template.sh"

lint: local-properties $(GRADLE) ## Run Android Lint on the debug variant
	@"$(ENV_RUN)" "$(GRADLE)" $(GRADLE_ARGS) :app:lintDebug

check: test unit-test apk ## Host + JVM tests and debug APK
	@"$(APK_INFO)" "$(APK_DEBUG)"
	@echo "check: ok"

all: check ## Alias for check
