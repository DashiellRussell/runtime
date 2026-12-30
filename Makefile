BUILD ?= .build
APP := $(BUILD)/Runtime.app
BIN := $(APP)/Contents/MacOS/Runtime
CLI := $(APP)/Contents/MacOS/runtimectl
HELPER := $(APP)/Contents/MacOS/runtime-helper
WIDGETS := $(APP)/Contents/PlugIns/RuntimeWidgets.appex
WIDGETS_BIN := $(WIDGETS)/Contents/MacOS/RuntimeWidgets
ACTIVITY := $(wildcard Sources/Activity/*.swift)
DAEMONS := $(APP)/Contents/Library/LaunchDaemons
# Leave empty for an ad hoc signature; set to a "Developer ID Application: …" or "Apple Development: …" identity to sign for real.
SIGN ?= -
# Rising per build so macOS swaps in a new widget extension rather than keeping the old one running.
BUILD_NUMBER := $(shell date +%Y%m%d%H%M)
RESOURCES := $(APP)/Contents/Resources
SWIFTC := xcrun swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -target $(shell uname -m)-apple-macosx14.0 -module-cache-path $(BUILD)/ModuleCache
CORE := $(wildcard Sources/RuntimeCore/*.swift)
VIEWS := $(filter-out Sources/Runtime/RuntimeApp.swift,$(wildcard Sources/Runtime/*.swift))

.PHONY: all app test previews
all: test app
$(BUILD):
	mkdir -p $@
$(BUILD)/tests: $(CORE) Tests/PreviewTests.swift Makefile | $(BUILD)
	$(SWIFTC) $(CORE) Tests/PreviewTests.swift -o $@
test: $(BUILD)/tests
	$(BUILD)/tests
$(BUILD)/artwork: $(CORE) $(VIEWS) $(ACTIVITY) Tools/Artwork.swift Makefile | $(BUILD)
	$(SWIFTC) $(CORE) $(VIEWS) $(ACTIVITY) Tools/Artwork.swift -Xlinker -weak_framework -Xlinker ActivityKit -o $@
previews: $(BUILD)/Hourglass.png
$(BUILD)/Hourglass.png: $(BUILD)/artwork
	$(BUILD)/artwork $(BUILD)
$(BUILD)/Runtime.icns: $(BUILD)/Hourglass.png
	iconutil -c icns $(BUILD)/Runtime.iconset -o $(BUILD)/Runtime.icns
$(BIN): $(CORE) $(VIEWS) $(ACTIVITY) Sources/Runtime/RuntimeApp.swift Info.plist Makefile | $(BUILD)
	mkdir -p $(APP)/Contents/MacOS $(RESOURCES)
	$(SWIFTC) -O $(CORE) $(VIEWS) $(ACTIVITY) Sources/Runtime/RuntimeApp.swift -Xlinker -weak_framework -Xlinker ActivityKit -o $@
$(CLI): $(CORE) Sources/CLI/main.swift Makefile | $(BUILD)
	mkdir -p $(APP)/Contents/MacOS
	$(SWIFTC) -O $(CORE) Sources/CLI/main.swift -o $@
$(HELPER): $(CORE) Sources/Helper/main.swift Makefile | $(BUILD)
	mkdir -p $(APP)/Contents/MacOS
	$(SWIFTC) -O $(CORE) Sources/Helper/main.swift -o $@
# The Live Activity extension needs the macOS 27.3 SDK (Xcode 27.3 or later).
$(WIDGETS_BIN): $(ACTIVITY) Sources/Widgets/RuntimeWidgets.swift Sources/Runtime/Hourglass.swift Resources/Widgets-Info.plist Makefile | $(BUILD)
	mkdir -p $(WIDGETS)/Contents/MacOS
	cp Resources/Widgets-Info.plist $(WIDGETS)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" $(WIDGETS)/Contents/Info.plist
	xcrun swiftc -swift-version 6 -target $(shell uname -m)-apple-macosx27.3 -module-cache-path $(BUILD)/ModuleCache -O -parse-as-library -application-extension -module-name RuntimeWidgets $(ACTIVITY) Sources/Widgets/RuntimeWidgets.swift Sources/Runtime/Hourglass.swift -Xlinker -e -Xlinker _NSExtensionMain -o $@
app: $(BIN) $(CLI) $(HELPER) $(WIDGETS_BIN) $(BUILD)/Runtime.icns
	mkdir -p $(DAEMONS)
	cp Resources/local.runtime.lidhelper.plist $(DAEMONS)/
	cp Info.plist $(APP)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" $(APP)/Contents/Info.plist
	cp $(BUILD)/Runtime.icns $(RESOURCES)/Runtime.icns
	codesign --force --sign "$(SIGN)" --timestamp=none --options runtime $(CLI)
	codesign --force --sign "$(SIGN)" --timestamp=none --options runtime --identifier local.runtime.helper $(HELPER)
	codesign --force --sign "$(SIGN)" --timestamp=none --options runtime --entitlements Resources/Widgets.entitlements $(WIDGETS)
	codesign --force --sign "$(SIGN)" --timestamp=none --options runtime $(APP)
	codesign --verify --strict $(APP)
