#import "PVNativeEntry.h"
#import "PVSplitController.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);

NSNotificationName const PVNativeEntryDidConsumeNotification = @"com.minis.pv.rebuild.native-entry-consumed";

typedef NS_ENUM(NSInteger, PVNativeEntryState) {
    PVNativeEntryIdle = 0,
    PVNativeEntryArmed = 1,
    PVNativeEntryBegan = 2,
    PVNativeEntryCommitted = 3,
};

static PVNativeEntryState gState = PVNativeEntryIdle;
static CFTimeInterval gBeganAt = 0;
static BOOL gInstalled = NO;
static BOOL gModifierObserved = NO;

static BOOL (*gOriginalSwitcherVisible)(id, SEL) = NULL;
static id (*gOriginalVisibleLayouts)(id, SEL) = NULL;
static id (*gOriginalAnimationAttributes)(id, SEL, id) = NULL;
static double (*gOriginalTitleOpacity)(id, SEL, NSInteger) = NULL;
static double (*gOriginalShadowOpacity)(id, SEL, NSInteger, NSInteger) = NULL;

static const char *PVStripType(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) type++;
    return type ?: "";
}

static BOOL PVMethodEncoding(Class cls, SEL selector, const char *expected) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    const char *actual = PVStripType(method_getTypeEncoding(method));
    return actual && strcmp(actual, expected) == 0;
}

static void PVFailOpen(const char *reason) {
    gState = PVNativeEntryIdle;
    gBeganAt = 0;
    gModifierObserved = NO;
    NSLog(@"[PV native entry] fail-open: %s", reason ?: "unknown");
}

static void PVObserveModifier(SEL selector, BOOL visible) {
    if (gState == PVNativeEntryIdle || gState == PVNativeEntryCommitted) return;
    if (PVSystemDeviceLocked()) { PVFailOpen("device-locked"); return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (gState == PVNativeEntryArmed) {
        if (selector == NSSelectorFromString(@"isSwitcherWindowVisible") && visible) {
            gState = PVNativeEntryBegan;
            gBeganAt = now;
            gModifierObserved = YES;
            PVLog(@"pv-entry-session-will-begin-home-gesture");
        }
        return;
    }
    if (gState != PVNativeEntryBegan || !gModifierObserved) return;
    if (now - gBeganAt > 1.5) { PVFailOpen("home-transition-deadline"); return; }
    // This callback is reached from the native Home/switcher modifier, not from
    // a touch recognizer. It is the transaction phase gate for this build.
    if (selector == NSSelectorFromString(@"animationAttributesForLayoutElement:") ||
        selector == NSSelectorFromString(@"titleAndIconOpacityForIndex:") ||
        selector == NSSelectorFromString(@"shadowOpacityForLayoutRole:atIndex:")) {
        gState = PVNativeEntryCommitted;
        PVLog(@"pv-entry-session-consume-home-transition phase=1");
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:PVNativeEntryDidConsumeNotification object:nil];
        });
    }
}

static BOOL PVHookSwitcherVisible(id self, SEL selector) {
    BOOL result = gOriginalSwitcherVisible ? gOriginalSwitcherVisible(self, selector) : NO;
    PVObserveModifier(selector, result);
    return result;
}
static id PVHookVisibleLayouts(id self, SEL selector) {
    id result = gOriginalVisibleLayouts ? gOriginalVisibleLayouts(self, selector) : nil;
    PVObserveModifier(selector, NO);
    return result;
}
static id PVHookAnimationAttributes(id self, SEL selector, id element) {
    id result = gOriginalAnimationAttributes ? gOriginalAnimationAttributes(self, selector, element) : nil;
    PVObserveModifier(selector, NO);
    return result;
}
static double PVHookTitleOpacity(id self, SEL selector, NSInteger index) {
    double result = gOriginalTitleOpacity ? gOriginalTitleOpacity(self, selector, index) : 0.0;
    PVObserveModifier(selector, NO);
    return result;
}
static double PVHookShadowOpacity(id self, SEL selector, NSInteger role, NSInteger index) {
    double result = gOriginalShadowOpacity ? gOriginalShadowOpacity(self, selector, role, index) : 0.0;
    PVObserveModifier(selector, NO);
    return result;
}

static void PVInstallModifierHooks(Class cls) {
    if (!cls) return;
    BOOL installedAny = NO;
    SEL visible = NSSelectorFromString(@"isSwitcherWindowVisible");
    SEL layouts = NSSelectorFromString(@"visibleAppLayouts");
    SEL animation = NSSelectorFromString(@"animationAttributesForLayoutElement:");
    SEL title = NSSelectorFromString(@"titleAndIconOpacityForIndex:");
    SEL shadow = NSSelectorFromString(@"shadowOpacityForLayoutRole:atIndex:");
    if (PVMethodEncoding(cls, visible, "B@:")) { MSHookMessageEx(cls, visible, (IMP)PVHookSwitcherVisible, (IMP *)&gOriginalSwitcherVisible); installedAny = YES; }
    else if (PVMethodEncoding(cls, visible, "c@:")) { MSHookMessageEx(cls, visible, (IMP)PVHookSwitcherVisible, (IMP *)&gOriginalSwitcherVisible); installedAny = YES; }
    if (PVMethodEncoding(cls, layouts, "@@:")) { MSHookMessageEx(cls, layouts, (IMP)PVHookVisibleLayouts, (IMP *)&gOriginalVisibleLayouts); installedAny = YES; }
    if (PVMethodEncoding(cls, animation, "@@:@")) { MSHookMessageEx(cls, animation, (IMP)PVHookAnimationAttributes, (IMP *)&gOriginalAnimationAttributes); installedAny = YES; }
    if (PVMethodEncoding(cls, title, "d@:q")) { MSHookMessageEx(cls, title, (IMP)PVHookTitleOpacity, (IMP *)&gOriginalTitleOpacity); installedAny = YES; }
    if (PVMethodEncoding(cls, shadow, "d@:qq")) { MSHookMessageEx(cls, shadow, (IMP)PVHookShadowOpacity, (IMP *)&gOriginalShadowOpacity); installedAny = YES; }
    if (installedAny) NSLog(@"[PV native entry] Home reveal modifier hooks installed on %s", class_getName(cls));
}

void PVNativeEntryInstallHooks(void) {
    if (gInstalled || ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    gInstalled = YES;
    Class parent = NSClassFromString(@"SBHomeScreenZoomSwitcherModifier");
    if (!parent) { NSLog(@"[PV native entry] Home reveal class unavailable"); return; }
    Class reveal = objc_getClass("PVHomeRevealModifier");
    if (!reveal) {
        reveal = objc_allocateClassPair(parent, "PVHomeRevealModifier", 0);
        if (reveal) objc_registerClassPair(reveal);
    }
    // The original uses a dynamically-created reveal modifier and only installs
    // methods whose runtime ABI matches. Never guess a private selector ABI.
    PVInstallModifierHooks(parent);
    PVInstallModifierHooks(NSClassFromString(@"SBHomeToFullScreenCenterZoomSwitcherModifier"));
    PVInstallModifierHooks(NSClassFromString(@"SBFullScreenToHomeSystemApertureSwitcherModifier"));
    if (!gOriginalSwitcherVisible) NSLog(@"[PV native entry] Home reveal overrides unavailable; no entry arming");
}

BOOL PVNativeEntryArm(void) {
    if (!NSThread.isMainThread) return NO;
    PVNativeEntryInstallHooks();
    if (!gOriginalSwitcherVisible) return NO;
    if (PVSystemDeviceLocked() || PVSystemSplitInterruptionActive()) return NO;
    gState = PVNativeEntryArmed;
    gBeganAt = 0;
    gModifierObserved = NO;
    PVLog(@"pv-entry-session-armed-native-home-transition");
    return YES;
}
void PVNativeEntryDisarm(void) {
    gState = PVNativeEntryIdle;
    gBeganAt = 0;
    gModifierObserved = NO;
}
BOOL PVNativeEntryIsArmed(void) {
    return gState == PVNativeEntryArmed || gState == PVNativeEntryBegan;
}
