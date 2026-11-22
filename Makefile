APP_NAME := workdeck
PROJECT := Workdeck.xcodeproj
SCHEME := Workdeck
CONFIGURATION ?= Release
DERIVED_DATA := build/DerivedData
APP_PATH := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)/$(APP_NAME).app

# コマンドラインツールだけが選ばれていると swift-testing と xcodebuild が使えないため、
# その場合は /Applications にある Xcode を使う。
ifeq ($(origin DEVELOPER_DIR),undefined)
ifneq (,$(findstring CommandLineTools,$(shell xcode-select -p 2>/dev/null)))
XCODE_APP := $(lastword $(sort $(wildcard /Applications/Xcode*.app)))
ifneq (,$(XCODE_APP))
export DEVELOPER_DIR := $(XCODE_APP)/Contents/Developer
endif
endif
endif

.PHONY: test generate build install clean

test:
	cd Packages/WorkdeckCore && swift test

generate:
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) \
		-derivedDataPath $(DERIVED_DATA) build

install: build
	rm -rf "/Applications/$(APP_NAME).app"
	ditto "$(APP_PATH)" "/Applications/$(APP_NAME).app"

clean:
	rm -rf build $(PROJECT) Packages/WorkdeckCore/.build
