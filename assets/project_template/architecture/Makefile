# Tasks of this project. `make help` lists them; `make` runs generate, format, analyze and test.
SHELL := /bin/bash -e -o pipefail
.DEFAULT_GOAL := all

# The environment: `make run` takes development, the builds take production, and ENV picks another
# one: `make run ENV=staging`. config/<environment>.json goes to --dart-define-from-file when it
# exists; an ENV without its file stops, so that a typo does not build the defaults.
define defines
$(if $(ENV),$(if $(wildcard config/$(ENV).json),,$(error There is no config/$(ENV).json))) \
	--dart-define=ENVIRONMENT=$(1) \
	$(if $(wildcard config/$(1).json),--dart-define-from-file=config/$(1).json)
endef
RUN_DEFINES = $(strip $(call defines,$(or $(ENV),development)))
BUILD_ENV = $(or $(ENV),production)
BUILD_DEFINES = $(strip $(call defines,$(BUILD_ENV)))

# The Sentry DSN (git-ignored, docs/rules/configuration.md): passed when the file exists, so a clone
# without it still runs and builds, and sends no crash reports.
SENTRY := $(if $(wildcard config/sentry.local.json),--dart-define-from-file=config/sentry.local.json,)

# Release builds are obfuscated; the symbols to read their stack traces go here. Keep this folder
# for every release and upload it to the crash reporter (docs/rules/security.md, "Obfuscation").
DEBUG_INFO_DIR := build/debug-info
RELEASE = --release --obfuscate --split-debug-info=$(DEBUG_INFO_DIR) $(BUILD_DEFINES) $(SENTRY)

# `make release` puts the store builds of this version and their symbols here.
VERSION = $(or $(shell sed -n "s/^version: *//p" pubspec.yaml),unversioned)
STORE_DIR = build/release/$(VERSION)

# A copy of the symbols outlives the project: `make clean` empties build/. Never put it into git; copy
# it where the signing key has its copy. SYMBOLS_DIR names another folder by its full path.
NAME = $(or $(shell sed -n "s/^name: *//p" pubspec.yaml),app)
SYMBOLS_DIR ?= $(HOME)/symbols

# $(1): the platform; $(2): other files that read the traces of this build, copied when they exist.
# The symbols of an earlier build with the same number are moved aside, not overwritten.
define keep_symbols
	@kept="$(SYMBOLS_DIR)/$(NAME)/$(VERSION)/$(1)"; \
	if [ -e "$$kept" ]; then mv "$$kept" "$$kept-$$(date +%Y%m%d-%H%M%S)"; fi; \
	mkdir -p "$$kept"; cp -R $(DEBUG_INFO_DIR)/. "$$kept/"; \
	if [ -e "$(2)" ]; then cp -R "$(2)" "$$kept/"; fi; \
	commit=$$(git describe --always --dirty --abbrev=40 2>/dev/null || echo unknown); \
	printf 'version: %s\ncommit: %s\n' "$(VERSION)" "$$commit" > "$$kept/build.txt"; \
	echo "A copy of the symbols to keep: $$kept"
endef

.PHONY: all
all: generate format analyze test ## Generate, format, analyze and test

.PHONY: ci
ci: ## What CI runs: locked dependencies, format check, generated code, analyze, test
	@flutter pub get --enforce-lockfile
	@bash scripts/format.bash --check
	@bash scripts/generate.bash
	@flutter analyze --no-pub
	@bash scripts/test.bash

.PHONY: precommit
precommit: all ## Check the branch before a commit

.PHONY: help
help: ## List the targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-18s\033[0m %s\n", $$1, $$2}'

.PHONY: get
get: ## Get the dependencies (also generates the localizations)
	@flutter pub get

.PHONY: upgrade
upgrade: ## Upgrade the dependencies within their constraints
	@flutter pub upgrade

.PHONY: upgrade-major
upgrade-major: ## Upgrade the dependencies to new major versions (rewrites pubspec.yaml)
	@flutter pub upgrade --major-versions

.PHONY: outdated
outdated: get ## List outdated dependencies
	@flutter pub outdated --show-all --dev-dependencies --transitive

.PHONY: generate
generate: get ## Generate code (freezed, drift, json) of the app and every package, and format it
	@bash scripts/generate.bash

.PHONY: watch
watch: get ## Regenerate code on every change
	@dart run build_runner watch --workspace --delete-conflicting-outputs

.PHONY: l10n
l10n: ## Generate the localizations from the .arb files
	@flutter gen-l10n

.PHONY: format
format: ## Format the code
	@bash scripts/format.bash

.PHONY: fix
fix: ## Apply the analyzer's fixes, then format
	@dart fix --apply
	@bash scripts/format.bash

.PHONY: analyze
analyze: get ## Check formatting and analyze
	@bash scripts/format.bash --check
	@flutter analyze --no-pub

.PHONY: test
test: get ## Run the tests of the app and every package, or TEST=<file or folder> of the app
	@$(if $(TEST),flutter test --no-pub $(TEST),bash scripts/test.bash)

.PHONY: run
run: get ## Run the app (DEVICE=<id>, ENV=<name>)
	@flutter run $(RUN_DEFINES) $(SENTRY) $(if $(DEVICE),-d $(DEVICE))

.PHONY: build-apk
build-apk: generate ## Build a release APK
	@flutter build apk $(RELEASE)

.PHONY: build-appbundle
build-appbundle: generate ## Build a release Android App Bundle
	@flutter build appbundle $(RELEASE)

.PHONY: build-ipa
build-ipa: generate ## Build a release iOS archive and IPA
	@flutter build ipa $(RELEASE)

.PHONY: build-macos
build-macos: generate ## Build a release macOS app
	@flutter build macos $(RELEASE)

.PHONY: build-windows
build-windows: generate ## Build a release Windows app
	@flutter build windows $(RELEASE)

.PHONY: build-linux
build-linux: generate ## Build a release Linux app
	@flutter build linux $(RELEASE)

.PHONY: build-web
build-web: generate ## Build a release web app; its source maps go to build/debug-info/web
	@flutter build web --release --source-maps $(BUILD_DEFINES)
	@rm -rf $(DEBUG_INFO_DIR)/web && mkdir -p $(DEBUG_INFO_DIR)/web
	@find build/web -name '*.dart.*map' -exec mv {} $(DEBUG_INFO_DIR)/web/ \;

.PHONY: release
release: release-android release-ios ## Build both store builds, check them and collect them

.PHONY: release-android
release-android: DEBUG_INFO_DIR = $(STORE_DIR)/symbols/android
release-android: check-config check-android-signing generate ## Build, check and collect the App Bundle for Google Play
	@rm -rf $(DEBUG_INFO_DIR) && flutter build appbundle $(RELEASE)
	@dart tool/dart/check_release.dart build/app/outputs/bundle/release/app-release.aab
	@mkdir -p $(STORE_DIR) && cp build/app/outputs/bundle/release/app-release.aab $(STORE_DIR)/
	@echo "The App Bundle and its symbols: $(STORE_DIR)"
	$(call keep_symbols,android,build/app/outputs/mapping/release/mapping.txt)

.PHONY: release-ios
release-ios: DEBUG_INFO_DIR = $(STORE_DIR)/symbols/ios
release-ios: check-config generate ## Build, check and collect the IPA for the App Store
	@rm -rf $(DEBUG_INFO_DIR) build/ios/ipa && flutter build ipa $(RELEASE)
	@dart tool/dart/check_release.dart build/ios/ipa/*.ipa
	@mkdir -p $(STORE_DIR) && cp build/ios/ipa/*.ipa $(STORE_DIR)/
	@echo "The IPA and its symbols: $(STORE_DIR)"
	$(call keep_symbols,ios,build/ios/archive/Runner.xcarchive/dSYMs)

# A store build needs its config, with every value filled in: without it the app ships the defaults
# of lib/_core/constant/config.dart.
.PHONY: check-config
check-config:
	@if [ ! -f config/$(BUILD_ENV).json ]; then \
		echo 'There is no config/$(BUILD_ENV).json. Create it: {"API_BASE_URL": "https://..."}'; exit 1; \
	fi
	@if grep -oE '"[^"]*"[[:space:]]*:[[:space:]]*""' config/$(BUILD_ENV).json; then \
		echo 'config/$(BUILD_ENV).json has empty values'; exit 1; \
	fi

# `flutter create` signs the release with the debug key, which Google Play refuses.
.PHONY: check-android-signing
check-android-signing:
	@if cat android/app/build.gradle* 2>/dev/null | sed -n '/release.*{/,/}/p' | \
		grep -E '^[[:space:]]*signingConfig *=? *signingConfigs\.(debug|getByName\("debug"\))[[:space:]]*$$' > /dev/null; then \
		echo 'android/app/build.gradle signs the release with the debug key.'; \
		echo 'Use your own: docs/rules/configuration.md, "Signing the Android release"'; exit 1; \
	fi

.PHONY: check-release
check-release: ## Look for secrets in the project, its git history and the release builds
	@dart tool/dart/check_release.dart

.PHONY: doctor
doctor: ## Check the Flutter installation
	@flutter doctor -v

.PHONY: clean
clean: ## Remove build output, coverage and generated tool files
	@flutter clean
	@rm -rf coverage
