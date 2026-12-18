ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PVRebuildPrefs
PVRebuildPrefs_FILES = RootListController.m
PVRebuildPrefs_FRAMEWORKS = UIKit
PVRebuildPrefs_PRIVATE_FRAMEWORKS = Preferences
PVRebuildPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
# 该 Theos 的 bundle.mk 未自动加 -F 到私有框架目录，需显式指定 SDK 内路径。
PVRebuildPrefs_LDFLAGS = -F$(THEOS)/sdks/iPhoneOS18.5.sdk/System/Library/PrivateFrameworks
PVRebuildPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
