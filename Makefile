APP_NAME   := Layout
BUNDLE_ID  := com.frasunek.layout
BUILD_DIR  := build
APP        := $(BUILD_DIR)/$(APP_NAME).app
# Stable signing identity keeps the Accessibility permission across rebuilds.
# Create one with scripts/create-signing-cert.sh, or override: make SIGN_ID="Apple Development: ..."
SIGN_ID    ?= $(shell security find-identity -p codesigning 2>/dev/null | grep -q '"Layout Local Signing"' && echo "Layout Local Signing" || echo "-")

.PHONY: all build app run install clean reset-permissions icon strings

all: app

build:
	swift build -c release

app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c release --show-bin-path)/$(APP_NAME)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/"
	cp -R Resources/en.lproj Resources/pl.lproj "$(APP)/Contents/Resources/"
	codesign --force --sign "$(SIGN_ID)" --identifier "$(BUNDLE_ID)" "$(APP)"
	@echo "Zbudowano $(APP) (podpis: $(SIGN_ID))"

run: app
	-pkill -x $(APP_NAME)
	open "$(APP)"

install: app
	-pkill -x $(APP_NAME)
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" /Applications/
	open "/Applications/$(APP_NAME).app"

# After an ad-hoc rebuild macOS keeps a stale Accessibility entry; reset it and grant again.
reset-permissions:
	tccutil reset Accessibility $(BUNDLE_ID)

# Regenerate Resources/AppIcon.icns from scripts/make-icon.swift
icon:
	swift scripts/make-icon.swift

# Regenerate Localizable.strings from scripts/gen-strings.py
strings:
	python3 scripts/gen-strings.py

clean:
	rm -rf .build $(BUILD_DIR)
