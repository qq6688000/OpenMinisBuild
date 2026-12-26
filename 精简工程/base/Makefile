TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard Preferences
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MacDock
MacDock_FILES = loader/Loader.c
MacDock_CFLAGS = -DMSBD_LINE_DOCK=1 -DMSBD_MINIMAL_DOCK=1 -DMSBD_BUILD_VERSION='"1.0.0"' -I$(THEOS)/vendor/include
MacDock_LDFLAGS = -L$(THEOS)/vendor/lib/iphone/roothide -lroothide
SUBPROJECTS += dock

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk

DOCK_PAYLOADS = DockMagnification DockMagnificationSettings

internal-stage::
	$(ECHO_NOTHING)set -eu; T="$(THEOS_STAGING_DIR)"; D="$$T/Library/MobileSubstrate/DynamicLibraries"; P="$$T/usr/lib/MacStatusBarAndDock"; B="$$T/Library/PreferenceBundles/DockMagnificationPrefs.bundle"; R="$$T/Library/PreferenceLoader/Preferences"; \
	mkdir -p "$$D" "$$P" "$$B" "$$R"; \
	rm -f "$$T/Library/LaunchDaemons/com.besiktasliseba.sshtoggled.plist" "$$T/Library/LaunchDaemons/com.besiktasliseba.chargelimit.plist" "$$T/DEBIAN/preinst" "$$T/DEBIAN/prerm"; \
	cp -f MacDock.plist "$$D/MacDock.plist"; \
	for n in $(DOCK_PAYLOADS); do test -f "$$D/$$n.dylib" || { echo "missing Dock payload $$n.dylib" >&2; exit 2; }; mv -f "$$D/$$n.dylib" "$$P/$$n.dylib"; rm -f "$$D/$$n.plist"; done; \
	cp -f dock/dockmagnificationprefs/Resources/Info.plist "$$B/Info.plist"; cp -f dock/dockmagnificationprefs/Resources/Root.plist "$$B/Root.plist"; \
	printf '{ entry = { bundle = "DockMagnificationPrefs"; cell = PSLinkCell; detail = DMRootListController; icon = icon.png; isController = 1; label = "Dock"; }; }\n' > "$$R/MacDockPrefs.plist"; \
	for f in "$$D/MacDock.dylib" "$$P/DockMagnification.dylib" "$$P/DockMagnificationSettings.dylib"; do test -f "$$f" || { echo "missing $$f" >&2; exit 2; }; n=$$(strings "$$f" | grep -Ec 'becomeFirstResponder|resignFirstResponder|canBecomeFirstResponder' || true); test "$$n" = 0 || { echo "forbidden responder selector in $$f: $$n" >&2; exit 3; }; done$(ECHO_END)
