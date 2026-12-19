ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PVRebuild
PVRebuild_FILES = Tweak.xm PVSplitController.m PVAppCatalog.m PVSplitSession.m PVKeyboardPlacement.m PVHomeLaunchCoordinator.m PVNativeGestureEntry.m PVSceneKeeper.m
PVRebuild_CFLAGS = -fobjc-arc -DPV_ARM64E_HEADER_ONLY -Wno-deprecated-declarations -Wno-incomplete-implementation -Wno-objc-protocol-method-implementation
PVRebuild_LDFLAGS = -Wl,-headerpad_max_install_names
PVRebuild_FRAMEWORKS = UIKit Foundation QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk

after-stage::
	python3 "$(CURDIR)/fix_roothide.py" "$(THEOS_STAGING_DIR)"
