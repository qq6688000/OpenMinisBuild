ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PVRebuildPrefs
# 该 Theos 不会自动把 bundle 的 Info.plist 装进载荷，需要显式加 staged 文件。
PVRebuildPrefs_EXTRA_FILES = $(CURDIR)/Info.plist
PVRebuildPrefs_FILES = RootListController.m
PVRebuildPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -I$(CURDIR)/include
PVRebuildPrefs_LDFLAGS = $(CURDIR)/include/Preferences/Preferences.tbd
PVRebuildPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
