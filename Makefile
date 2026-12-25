APP_NAME := type-less
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS := $(APP_BUNDLE)/Contents
MACOS_DIR := $(CONTENTS)/MacOS
RESOURCES := $(CONTENTS)/Resources
VERSION := $(shell cat VERSION)
BUILD_NUMBER := $(shell git rev-list --count HEAD 2>/dev/null || echo 1)
# ARCH=universal builds one app for Apple Silicon and Intel Macs (used for releases).
ARCH ?= $(shell uname -m)
HOST_ARCH := $(shell uname -m)
SDK := $(shell xcrun --show-sdk-path)
MIN_MACOS := 13.0
BASE_FLAGS := -swift-version 5 -parse-as-library -sdk $(SDK)
SWIFT_FLAGS := $(BASE_FLAGS) -target $(if $(filter universal,$(ARCH)),$(HOST_ARCH),$(ARCH))-apple-macosx$(MIN_MACOS)
DMG := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg
# FoundationModels (Apple Intelligence) only exists on macOS 26+: link it weakly so the app
# still launches on macOS 13–15, where on-device cleanup is simply unavailable.
LINK_FLAGS := -Xlinker -weak_framework -Xlinker FoundationModels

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
	Sources/Providers/KeyTester.swift \
	Sources/Languages/SpeechLanguage.swift \
	Sources/OnDevice/EngineRouting.swift \
	Sources/Updates/UpdateChecker.swift \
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

.PHONY: all run check typecheck test validate secrets hooks clean dev-identity reset-permissions icon marketing dmg release

all: $(MACOS_DIR)/$(APP_NAME)

$(MACOS_DIR)/$(APP_NAME): $(SOURCES) Info.plist TypeLess.entitlements VERSION Resources/AppIcon.icns $(wildcard Resources/Fonts/*)
	@mkdir -p "$(MACOS_DIR)" "$(RESOURCES)/Fonts"
ifeq ($(ARCH),universal)
	swiftc $(BASE_FLAGS) -O $(LINK_FLAGS) -target arm64-apple-macosx$(MIN_MACOS) -o "$(BUILD_DIR)/$(APP_NAME)-arm64" $(SOURCES)
	swiftc $(BASE_FLAGS) -O $(LINK_FLAGS) -target x86_64-apple-macosx$(MIN_MACOS) -o "$(BUILD_DIR)/$(APP_NAME)-x86_64" $(SOURCES)
	lipo -create -output "$(MACOS_DIR)/$(APP_NAME)" "$(BUILD_DIR)/$(APP_NAME)-arm64" "$(BUILD_DIR)/$(APP_NAME)-x86_64"
	@rm -f "$(BUILD_DIR)/$(APP_NAME)-arm64" "$(BUILD_DIR)/$(APP_NAME)-x86_64"
else
	swiftc $(SWIFT_FLAGS) -O $(LINK_FLAGS) -o "$(MACOS_DIR)/$(APP_NAME)" $(SOURCES)
endif
	@cp Info.plist "$(CONTENTS)/Info.plist"
	@plutil -replace CFBundleShortVersionString -string "$(VERSION)" "$(CONTENTS)/Info.plist"
	@plutil -replace CFBundleVersion -string "$(BUILD_NUMBER)" "$(CONTENTS)/Info.plist"
	@cp Resources/AppIcon.icns "$(RESOURCES)/AppIcon.icns"
	@cp Resources/Fonts/*.ttf Resources/Fonts/*.txt "$(RESOURCES)/Fonts/"
	@cp THIRD_PARTY_NOTICES.md LICENSE "$(RESOURCES)/"
	@codesign --force --options runtime --entitlements TypeLess.entitlements --sign "$(CODESIGN_IDENTITY)" "$(APP_BUNDLE)" \
		|| { echo ""; \
		     echo "Signing with \"$(CODESIGN_IDENTITY)\" failed. If macOS asks to let codesign use the key,"; \
		     echo "enter your Mac login password and click Always Allow. If no dialog appears, run:"; \
		     echo "  security unlock-keychain ~/Library/Keychains/login.keychain-db"; \
		     echo "then try again. To build without it: make CODESIGN_IDENTITY=-"; \
		     rm -f "$(MACOS_DIR)/$(APP_NAME)"; exit 1; }
	@echo "Built $(APP_BUNDLE) $(VERSION) ($(ARCH), signed with: $(CODESIGN_IDENTITY))"

# Re-renders the app icon from Inky's drawing code. The results are committed, so builds don't need this.
icon:
	@mkdir -p "$(BUILD_DIR)/AppIcon.iconset"
	swiftc $(SWIFT_FLAGS) -o "$(BUILD_DIR)/render-icon" scripts/render-icon.swift \
		Sources/UI/Mascot/MascotView.swift Sources/UI/Theme/Colors.swift Sources/UI/Theme/Fonts.swift
	"$(BUILD_DIR)/render-icon" Resources/AppIcon.png
	@for size in 16 32 128 256 512; do \
		sips -z $$size $$size Resources/AppIcon.png --out "$(BUILD_DIR)/AppIcon.iconset/icon_$${size}x$${size}.png" >/dev/null; \
		double=$$((size * 2)); \
		sips -z $$double $$double Resources/AppIcon.png --out "$(BUILD_DIR)/AppIcon.iconset/icon_$${size}x$${size}@2x.png" >/dev/null; \
	done
	iconutil -c icns -o Resources/AppIcon.icns "$(BUILD_DIR)/AppIcon.iconset"
	@rm -r "$(BUILD_DIR)/AppIcon.iconset"
	@echo "Updated Resources/AppIcon.png and Resources/AppIcon.icns"

# Re-renders the social preview card and the website's Inky images (docs/assets). Results are committed.
marketing:
	@mkdir -p "$(BUILD_DIR)" docs/assets
	swiftc $(SWIFT_FLAGS) -o "$(BUILD_DIR)/render-marketing" scripts/render-marketing.swift \
		Sources/UI/Mascot/MascotView.swift Sources/UI/Theme/Colors.swift Sources/UI/Theme/Fonts.swift
	"$(BUILD_DIR)/render-marketing" Resources/Fonts docs/assets

# A drag-to-Applications disk image, made only with Apple's built-in tools.
dmg: all
	@rm -rf "$(BUILD_DIR)/dmg-staging" "$(DMG)"
	@mkdir -p "$(BUILD_DIR)/dmg-staging"
	@cp -R "$(APP_BUNDLE)" "$(BUILD_DIR)/dmg-staging/"
	@ln -s /Applications "$(BUILD_DIR)/dmg-staging/Applications"
	hdiutil create -volname "$(APP_NAME) $(VERSION)" -srcfolder "$(BUILD_DIR)/dmg-staging" -fs HFS+ -format UDZO -ov "$(DMG)" >/dev/null
	@rm -rf "$(BUILD_DIR)/dmg-staging"
	@cd "$(BUILD_DIR)" && shasum -a 256 "$(notdir $(DMG))" > "$(notdir $(DMG)).sha256"
	@echo "Created $(DMG)"
	@cat "$(DMG).sha256"

# What GitHub Actions publishes: a clean, universal, ad-hoc-signed build packed into a DMG.
release:
	$(MAKE) clean
	$(MAKE) dmg ARCH=universal CODESIGN_IDENTITY=-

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
	@ruby -e 'require "yaml"; ARGV.each { |f| YAML.load_file(f) }' $(wildcard .github/workflows/*.yml)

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
