ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PVRebuildPrefs
PVRebuildPrefs_FILES = RootListController.m
PVRebuildPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -I$(CURDIR)/include
PVRebuildPrefs_LDFLAGS = $(CURDIR)/include/Preferences/Preferences.tbd
PVRebuildPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
