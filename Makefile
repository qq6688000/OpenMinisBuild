TARGET := iphone:clang:latest:16.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = thermalmonitord

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FrostBoost
FrostBoost_FILES = FrostBoost.m
FrostBoost_FRAMEWORKS = Foundation
FrostBoost_CFLAGS = -fobjc-arc -Wall
FrostBoost_LDFLAGS = -install_name @loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib

include $(THEOS)/makefiles/tweak.mk

BUNDLE_NAME = FrostBoostPrefs
FrostBoostPrefs_FILES = Settings.m
FrostBoostPrefs_INSTALL_PATH = /Library/PreferenceBundles
FrostBoostPrefs_FRAMEWORKS = UIKit Foundation
FrostBoostPrefs_CFLAGS = -fobjc-arc -Wall
FrostBoostPrefs_LDFLAGS = -undefined dynamic_lookup

include $(THEOS)/makefiles/bundle.mk
