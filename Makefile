APP_DIR := TemperatureBar.app
CONFIG ?= release

.PHONY: all app run install clean

all: app

build:
	swift build -c $(CONFIG)

app: build
	rm -rf "$(APP_DIR)"
	mkdir -p "$(APP_DIR)/Contents/MacOS"
	cp .build/$(CONFIG)/TemperatureBar "$(APP_DIR)/Contents/MacOS/"
	cp Support/Info.plist "$(APP_DIR)/Contents/Info.plist"
	codesign --force --sign - "$(APP_DIR)"

run: app
	open "$(APP_DIR)"

install: app
	mkdir -p /Applications
	rm -rf "/Applications/$(APP_DIR)"
	cp -R "$(APP_DIR)" /Applications/

clean:
	swift package clean
	rm -rf "$(APP_DIR)"
