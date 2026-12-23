APP_NAME := type-less
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS := $(APP_BUNDLE)/Contents
MACOS_DIR := $(CONTENTS)/MacOS
RESOURCES := $(CONTENTS)/Resources
ARCH ?= $(shell uname -m)
SDK := $(shell xcrun --show-sdk-path)
TARGET := $(ARCH)-apple-macosx13.0
SWIFT_FLAGS := -swift-version 5 -parse-as-library -sdk $(SDK) -target $(TARGET)

# Sign with a stable local identity when it exists, so macOS keeps the Microphone and
# Accessibility permissions across rebuilds. Falls back to ad-hoc signing ("-"), which
# works but makes macOS ask for Accessibility again after every rebuild.
# Create the identity once with: make dev-identity
DEV_IDENTITY := type-less Dev
CODESIGN_IDENTITY ?= $(shell security find-identity -p codesigning 2>/dev/null | grep -q "$(DEV_IDENTITY)" && echo "$(DEV_IDENTITY)" || echo "-")

SOURCES := $(shell find Sources -name '*.swift' -type f | LC_ALL=C sort)

# Tests compile only the logic that needs no running app (no window, mic or event tap).
TEST_PRODUCTION_SOURCES := \
	Sources/Audio/AudioRecorder.swift \
	Sources/Context/AppContext.swift \
	Sources/EditMode/EditService.swift \
	Sources/History/HistoryStore.swift \
	Sources/Providers/ProviderPreset.swift \
	Sources/Hotkey/DictationShortcutStateMachine.swift \
	Sources/Hotkey/ShortcutTrigger.swift \
	Sources/Insertion/ClipboardPaster.swift \
	Sources/Insertion/InsertionCore.swift \
	Sources/Providers/APIClient.swift \
	Sources/Providers/CleanupService.swift \
	Sources/Providers/RetryPolicy.swift \
	Sources/Providers/TranscriptionService.swift \
	Sources/Providers/VocabularyPrompt.swift \
	Sources/Storage/AppSettings.swift
TEST_SOURCES := $(shell find Tests -name '*.swift' -type f | LC_ALL=C sort)
TEST_RUNNER := $(BUILD_DIR)/TypeLessTests

.PHONY: all run check typecheck test validate secrets hooks clean dev-identity reset-permissions

all: $(MACOS_DIR)/$(APP_NAME)

$(MACOS_DIR)/$(APP_NAME): $(SOURCES) Info.plist TypeLess.entitlements $(wildcard Resources/Fonts/*)
	@mkdir -p "$(MACOS_DIR)" "$(RESOURCES)/Fonts"
	swiftc $(SWIFT_FLAGS) -O -o "$(MACOS_DIR)/$(APP_NAME)" $(SOURCES)
	@cp Info.plist "$(CONTENTS)/Info.plist"
	@cp Resources/Fonts/*.ttf Resources/Fonts/*.txt "$(RESOURCES)/Fonts/"
	@cp THIRD_PARTY_NOTICES.md "$(RESOURCES)/"
	@codesign --force --options runtime --entitlements TypeLess.entitlements --sign "$(CODESIGN_IDENTITY)" "$(APP_BUNDLE)" \
		|| { echo ""; \
		     echo "Signing with \"$(CODESIGN_IDENTITY)\" failed. If macOS asks to let codesign use the key,"; \
		     echo "enter your Mac login password and click Always Allow. If no dialog appears, run:"; \
		     echo "  security unlock-keychain ~/Library/Keychains/login.keychain-db"; \
		     echo "then try again. To build without it: make CODESIGN_IDENTITY=-"; \
		     rm -f "$(MACOS_DIR)/$(APP_NAME)"; exit 1; }
	@echo "Built $(APP_BUNDLE) (signed with: $(CODESIGN_IDENTITY))"

run: all
	@pkill -x "$(APP_NAME)" 2>/dev/null || true
	@while pgrep -x "$(APP_NAME)" >/dev/null; do sleep 0.2; done; sleep 1
	open "$(APP_BUNDLE)"

check: typecheck test validate secrets

typecheck:
	swiftc $(SWIFT_FLAGS) -typecheck -warnings-as-errors $(SOURCES)

test:
	@mkdir -p "$(BUILD_DIR)"
	swiftc $(SWIFT_FLAGS) -warnings-as-errors -o "$(TEST_RUNNER)" $(TEST_PRODUCTION_SOURCES) $(TEST_SOURCES)
	@"$(TEST_RUNNER)"

validate:
	plutil -lint Info.plist TypeLess.entitlements
	@bash -n scripts/create-dev-identity.sh
	@bash -n scripts/check-secrets.sh

# Fails if anything that looks like a key, token, certificate or private data would be committed.
secrets:
	@bash scripts/check-secrets.sh

# Installs a git pre-commit hook that runs the secret scan before every commit.
hooks:
	@mkdir -p .git/hooks
	@printf '#!/bin/sh\nexec bash scripts/check-secrets.sh\n' > .git/hooks/pre-commit
	@chmod +x .git/hooks/pre-commit
	@echo "Installed pre-commit secret scan."

clean:
	rm -rf "$(BUILD_DIR)"

# One-time: create a self-signed code-signing identity in your login keychain.
dev-identity:
	bash scripts/create-dev-identity.sh "$(DEV_IDENTITY)"

# Clears type-less from the Microphone and Accessibility lists (useful after ad-hoc rebuilds).
reset-permissions:
	tccutil reset Accessibility app.typeless || true
	tccutil reset Microphone app.typeless || true
