# ".noindex" keeps this build copy out of Spotlight, so "Ghost" in Spotlight opens the installed app.
APP := build.noindex/Ghost.app
# /Applications is admin-only on managed Macs; ~/Applications works the same for Spotlight and Launchpad.
INSTALL_DIR ?= $(HOME)/Applications
# Sign with your first Apple Development certificate so macOS remembers Microphone / Speech /
# folder permissions across rebuilds (ad-hoc signatures change every build). Override with
# `make app SIGN_ID=-` for ad-hoc.
SIGN_ID ?= $(or $(shell security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development" | head -1 | awk '{print $$2}'),-)

.PHONY: app install release icon test clean

app:
	swift build -c release --product GhostTerminal
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/GhostTerminal $(APP)/Contents/MacOS/GhostTerminal
	mkdir -p $(APP)/Contents/Resources
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign "$(SIGN_ID)" $(APP)
	@echo "Built $(APP)"

# Copy into ~/Applications so Ghost opens from Spotlight, Launchpad and Finder like any Mac app.
install: app
	mkdir -p $(INSTALL_DIR)
	rm -rf $(INSTALL_DIR)/Ghost.app
	cp -R $(APP) $(INSTALL_DIR)/Ghost.app
	@echo "Installed $(INSTALL_DIR)/Ghost.app"

# Public download: universal (Apple silicon + Intel), ad-hoc signed (free; no Apple Developer ID),
# packaged as dist/Ghost.zip (used by install.sh) and dist/Ghost.dmg (Download button), with SHA-256 files.
VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
REL_APP := dist/stage/Ghost.app

release:
	swift build -c release --product GhostTerminal --arch arm64 --arch x86_64
	rm -rf dist
	mkdir -p $(REL_APP)/Contents/MacOS $(REL_APP)/Contents/Resources
	cp "$$(swift build -c release --product GhostTerminal --arch arm64 --arch x86_64 --show-bin-path)/GhostTerminal" $(REL_APP)/Contents/MacOS/GhostTerminal
	cp Resources/Info.plist $(REL_APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(REL_APP)/Contents/Resources/AppIcon.icns
	cp LICENSE THIRD_PARTY_NOTICES.md $(REL_APP)/Contents/Resources/
	codesign --force --sign - $(REL_APP)
	codesign --verify --strict $(REL_APP)
	cd dist/stage && ditto -c -k --keepParent Ghost.app ../Ghost.zip
	ln -s /Applications dist/stage/Applications
	hdiutil create -volname "Ghost $(VERSION)" -srcfolder dist/stage -ov -format UDZO dist/Ghost.dmg >/dev/null
	cd dist && shasum -a 256 Ghost.zip > Ghost.zip.sha256 && shasum -a 256 Ghost.dmg > Ghost.dmg.sha256
	rm -rf dist/stage
	@echo "Release $(VERSION) in dist/:" && ls -lh dist

icon:
	swift Scripts/make-icon.swift Resources

# Start the app in marker mode, then run the capture test against it.
test: app
	swift build -c release --product ghost-capture-test
	open -n $(APP) --args --marker
	sleep 3
	.build/release/ghost-capture-test --out capture-out

clean:
	rm -rf build build.noindex capture-out dist
