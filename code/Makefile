THEOS ?= $(HOME)/theos
THEOS_PACKAGE_SCHEME = roothide
TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
TWEAK_NAME = StagePad
StagePad_FILES = StagePad.x TPPrefsObserver.m NSUserDefaults+hook.x
StagePad_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-incomplete-implementation -Wno-objc-protocol-method-implementation
StagePad_FRAMEWORKS = UIKit Foundation QuartzCore
StagePad_LIBRARIES = MobileGestalt
StagePad_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
