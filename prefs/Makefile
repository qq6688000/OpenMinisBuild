ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PVRebuildPrefs
PVRebuildPrefs_FILES = RootListController.m
PVRebuildPrefs_FRAMEWORKS = UIKit
PVRebuildPrefs_PRIVATE_FRAMEWORKS = Preferences
PVRebuildPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PVRebuildPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
