BUILD ?= .build
APP := $(BUILD)/Runtime.app
BIN := $(APP)/Contents/MacOS/Runtime
CLI := $(APP)/Contents/MacOS/runtimectl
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
$(BUILD)/artwork: $(CORE) $(VIEWS) Tools/Artwork.swift Makefile | $(BUILD)
	$(SWIFTC) $(CORE) $(VIEWS) Tools/Artwork.swift -o $@
previews: $(BUILD)/Hourglass.png
$(BUILD)/Hourglass.png: $(BUILD)/artwork
	$(BUILD)/artwork $(BUILD)
$(BUILD)/Runtime.icns: $(BUILD)/Hourglass.png
	iconutil -c icns $(BUILD)/Runtime.iconset -o $(BUILD)/Runtime.icns
$(BIN): $(CORE) $(VIEWS) Sources/Runtime/RuntimeApp.swift Info.plist Makefile | $(BUILD)
	mkdir -p $(APP)/Contents/MacOS $(RESOURCES)
	$(SWIFTC) -O $(CORE) $(VIEWS) Sources/Runtime/RuntimeApp.swift -o $@
$(CLI): $(CORE) Sources/CLI/main.swift Makefile | $(BUILD)
	mkdir -p $(APP)/Contents/MacOS
	$(SWIFTC) -O $(CORE) Sources/CLI/main.swift -o $@
app: $(BIN) $(CLI) $(BUILD)/Runtime.icns
	cp Info.plist $(APP)/Contents/Info.plist
	cp $(BUILD)/Runtime.icns $(RESOURCES)/Runtime.icns
	codesign --force --sign - --timestamp=none $(CLI)
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --strict $(APP)
