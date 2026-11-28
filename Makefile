APP_DIR := TemperatureBar.app
CONFIG ?= release
SWIFT_FLAGS ?=
STRINGS := Support/Localizable.xcstrings
ICON_PNG := Support/AppIcon.png
ICONSET := .build/AppIcon.iconset

.PHONY: all build app run install test preview strings clean

all: app

build:
	swift build $(SWIFT_FLAGS) -c $(CONFIG)

app: build
	rm -rf "$(APP_DIR)" "$(ICONSET)"
	mkdir -p "$(APP_DIR)/Contents/MacOS" "$(APP_DIR)/Contents/Resources" "$(ICONSET)"
	cp "$$(swift build $(SWIFT_FLAGS) -c $(CONFIG) --show-bin-path)/TemperatureBar" "$(APP_DIR)/Contents/MacOS/"
	cp Support/Info.plist "$(APP_DIR)/Contents/Info.plist"
	xcrun xcstringstool compile "$(STRINGS)" --output-directory "$(APP_DIR)/Contents/Resources"
	for s in 16 32 128 256 512; do \
		sips -z $$s $$s "$(ICON_PNG)" --out "$(ICONSET)/icon_$${s}x$${s}.png" >/dev/null; \
		d=$$((s * 2)); \
		sips -z $$d $$d "$(ICON_PNG)" --out "$(ICONSET)/icon_$${s}x$${s}@2x.png" >/dev/null; \
	done
	iconutil -c icns "$(ICONSET)" -o "$(APP_DIR)/Contents/Resources/AppIcon.icns"
	rm -rf "$(ICONSET)"
	codesign --force --sign - "$(APP_DIR)"

run: app
	-pkill -x TemperatureBar
	open "$(APP_DIR)"

install: app
	-pkill -x TemperatureBar
	mkdir -p /Applications
	rm -rf "/Applications/$(APP_DIR)"
	cp -R "$(APP_DIR)" /Applications/

test:
	swift test $(SWIFT_FLAGS)

preview:
	swift build $(SWIFT_FLAGS) && .build/debug/TempBarPreview

# 修改 scripts/gen_xcstrings.py 中的文案后重新生成字符串目录
strings:
	python3 scripts/gen_xcstrings.py

clean:
	swift package clean
	rm -rf "$(APP_DIR)"
