THEOS ?= $(HOME)/theos
THEOS_PACKAGE_SCHEME = roothide
TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
TWEAK_NAME = CardMerge
PACKAGE_VERSION := $(shell python3 -c 'from pathlib import Path; print(next(x.split(":", 1)[1].strip() for x in Path("control").read_text().splitlines() if x.startswith("Version:")))')
CardMerge_FILES = Tweak.m CardMergeUI.m TSLog.m TSSceneBridge.m TSPane.m TSSplitManager.m TSUI.m TSProbe.m
CardMerge_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -DTS_VERSION='"$(PACKAGE_VERSION)"'
CardMerge_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics
CardMerge_LIBRARIES = objc
CardMerge_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
