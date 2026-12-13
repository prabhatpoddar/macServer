APP_NAME = ServerCTL
BUILD_DIR = .build/release
APP_BUNDLE = $(APP_NAME).app
ICON_PNG = Resources/AppIcon.png
ICON_ICNS = Resources/AppIcon.icns

.PHONY: build icon app run clean dmg pkg

export SDKROOT ?= $(shell if [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]; then echo /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk; else xcrun --show-sdk-path; fi)

build:
	-killall ServerCTL 2>/dev/null || true
	swift build -c release -j 2

icon: $(ICON_PNG)
	mkdir -p Resources/AppIcon.iconset
	sips -z 16 16     "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_16x16.png >/dev/null
	sips -z 32 32     "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_16x16@2x.png >/dev/null
	sips -z 32 32     "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_32x32.png >/dev/null
	sips -z 64 64     "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_32x32@2x.png >/dev/null
	sips -z 128 128   "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_128x128.png >/dev/null
	sips -z 256 256   "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_128x128@2x.png >/dev/null
	sips -z 256 256   "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_256x256.png >/dev/null
	sips -z 512 512   "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_256x256@2x.png >/dev/null
	sips -z 512 512   "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_512x512.png >/dev/null
	sips -z 1024 1024 "$(ICON_PNG)" --out Resources/AppIcon.iconset/icon_512x512@2x.png >/dev/null
	iconutil -c icns Resources/AppIcon.iconset -o "$(ICON_ICNS)"
	rm -rf Resources/AppIcon.iconset

app: build
	rm -rf "$(APP_BUNDLE)"
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	cp "$(BUILD_DIR)/$(APP_NAME)" "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	cp Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	cp "$(ICON_ICNS)" "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"
	cp Resources/LoginBackground.png "$(APP_BUNDLE)/Contents/Resources/LoginBackground.png"
	cp -R Resources/terminal "$(APP_BUNDLE)/Contents/Resources/terminal"
	@if [ "$(BUNDLE_ENV)" = "1" ] && [ -f .env ]; then cp .env "$(APP_BUNDLE)/Contents/Resources/.env"; fi
	chmod +x "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	codesign --force --deep --sign - "$(APP_BUNDLE)"
	touch "$(APP_BUNDLE)"
	@echo "Built $(APP_BUNDLE)"

dmg: app
	chmod +x scripts/create_dmg.sh
	./scripts/create_dmg.sh

pkg: app
	chmod +x scripts/create_pkg.sh
	./scripts/create_pkg.sh

run: app
	-killall ServerCTL 2>/dev/null; sleep 0.4
	open -n "$(APP_BUNDLE)"

clean:
	rm -rf .build build_user "$(APP_BUNDLE)" $(APP_NAME).dmg $(APP_NAME).pkg .dmg_staging .pkg_staging
