// 全景分屏重制 · 原生 Home 转场入口（按 PanoramicView 1.2.7 已证实结构重写）
// 依据：原版 _PVInstallEntryHooks 动态创建 PVHomeRevealModifier（父类
// SBHomeScreenZoomSwitcherModifier），对系统 modifier 方法做签名匹配后才
// 通过 MSHookMessageEx 安装。六个真实 selector/type：
//   visibleAppLayouts                              @@:
//   opacityForLayoutRole:inAppLayout:atIndex:      d@:q@Q
//   animationAttributesForLayoutElement:           @@:@
//   isSwitcherWindowVisible                        B@:
//   frameForIndex:                                 {CGRect={CGPoint=dd}{CGSize=dd}}@:Q
//   scaleForIndex:                                 d@:Q
#import "PVNativeEntry.h"
#import "PVSplitController.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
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

static NSString * const kSelVisibleAppLayouts   = @"visibleAppLayouts";
static NSString * const kSelOpacityForRole      = @"opacityForLayoutRole:inAppLayout:atIndex:";
static NSString * const kSelAnimationAttributes = @"animationAttributesForLayoutElement:";
static NSString * const kSelSwitcherVisible     = @"isSwitcherWindowVisible";
static NSString * const kSelFrameForIndex       = @"frameForIndex:";
static NSString * const kSelScaleForIndex       = @"scaleForIndex:";

static const char * const kTypeVisibleAppLayouts   = "@@:";
static const char * const kTypeOpacityForRole      = "d@:q@Q";
static const char * const kTypeAnimationAttributes = "@@:@";
static const char * const kTypeSwitcherVisible     = "B@:";
static const char * const kTypeFrameForIndex       = "{CGRect={CGPoint=dd}{CGSize=dd}}@:Q";
static const char * const kTypeScaleForIndex       = "d@:Q";

static id      (*gOrigVisibleAppLayouts)(id, SEL) = NULL;
static double  (*gOrigOpacityForRole)(id, SEL, NSInteger, id, NSUInteger) = NULL;
static id      (*gOrigAnimationAttributes)(id, SEL, id) = NULL;
static BOOL    (*gOrigSwitcherVisible)(id, SEL) = NULL;
static CGRect  (*gOrigFrameForIndex)(id, SEL, NSUInteger) = NULL;
static double  (*gOrigScaleForIndex)(id, SEL, NSUInteger) = NULL;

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
    NSLog(@"[PV native entry] fail-open: %s", reason ?: "unknown");
}

static void PVObserveModifier(SEL selector, double progress) {
    if (gState == PVNativeEntryIdle || gState == PVNativeEntryCommitted) return;
    if (PVSystemDeviceLocked()) { PVFailOpen("device-locked"); return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (gState == PVNativeEntryArmed) {
        // 原版：系统 Home 手势进入 PV 会话时 willBeginHomeGesture 触发；
        // 这里以 SBHomeGestureSwitcherModifier 的 handleGestureEvent: 作为开始。
        if (selector == NSSelectorFromString(@"handleGestureEvent:") || selector == NSSelectorFromString(@"_inMultitaskingForLocation:translation:")) {
            gState = PVNativeEntryBegan;
            gBeganAt = now;
            PVLog(@"pv-entry-session-will-begin-home-gesture");
        }
        return;
    }
    if (gState != PVNativeEntryBegan) return;
    if (now - gBeganAt > 1.5) { PVFailOpen("home-transition-deadline"); return; }
    // 原版 consumeHomeTransitionForController:event:phase: 只在 phase==1 且
    // <1.5s 窗口内提交 transaction；这里用修饰器回调作为 phase 门控。
    gState = PVNativeEntryCommitted;
    PVLog(@"pv-entry-session-consume-home-transition phase=1");
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:PVNativeEntryDidConsumeNotification object:nil];
    });
}

static id PVHookVisibleAppLayouts(id self, SEL selector) {
    id result = gOrigVisibleAppLayouts ? gOrigVisibleAppLayouts(self, selector) : nil;
    PVObserveModifier(selector, 0.0);
    return result;
}
static double PVHookOpacityForRole(id self, SEL selector, NSInteger role, id layout, NSUInteger index) {
    double result = gOrigOpacityForRole ? gOrigOpacityForRole(self, selector, role, layout, index) : 1.0;
    PVObserveModifier(selector, 0.0);
    return result;
}
static id PVHookAnimationAttributes(id self, SEL selector, id element) {
    id result = gOrigAnimationAttributes ? gOrigAnimationAttributes(self, selector, element) : nil;
    PVObserveModifier(selector, 0.0);
    return result;
}
static BOOL PVHookSwitcherVisible(id self, SEL selector) {
    BOOL result = gOrigSwitcherVisible ? gOrigSwitcherVisible(self, selector) : NO;
    PVObserveModifier(selector, result ? 1.0 : 0.0);
    return result;
}
static CGRect PVHookFrameForIndex(id self, SEL selector, NSUInteger index) {
    CGRect result = gOrigFrameForIndex ? gOrigFrameForIndex(self, selector, index) : CGRectZero;
    PVObserveModifier(selector, 0.0);
    return result;
}
static double PVHookScaleForIndex(id self, SEL selector, NSUInteger index) {
    double result = gOrigScaleForIndex ? gOrigScaleForIndex(self, selector, index) : 1.0;
    PVObserveModifier(selector, 0.0);
    return result;
}

static BOOL PVInstallModifierHooks(Class cls) {
    if (!cls) return NO;
    BOOL installedAny = NO;
    SEL visible = NSSelectorFromString(kSelSwitcherVisible);
    SEL layouts = NSSelectorFromString(kSelVisibleAppLayouts);
    SEL opacity = NSSelectorFromString(kSelOpacityForRole);
    SEL anim = NSSelectorFromString(kSelAnimationAttributes);
    SEL frame = NSSelectorFromString(kSelFrameForIndex);
    SEL scale = NSSelectorFromString(kSelScaleForIndex);
    if (PVMethodEncoding(cls, layouts, kTypeVisibleAppLayouts)) { MSHookMessageEx(cls, layouts, (IMP)PVHookVisibleAppLayouts, (IMP *)&gOrigVisibleAppLayouts); installedAny = YES; }
    if (PVMethodEncoding(cls, opacity, kTypeOpacityForRole)) { MSHookMessageEx(cls, opacity, (IMP)PVHookOpacityForRole, (IMP *)&gOrigOpacityForRole); installedAny = YES; }
    if (PVMethodEncoding(cls, anim, kTypeAnimationAttributes)) { MSHookMessageEx(cls, anim, (IMP)PVHookAnimationAttributes, (IMP *)&gOrigAnimationAttributes); installedAny = YES; }
    if (PVMethodEncoding(cls, visible, kTypeSwitcherVisible)) { MSHookMessageEx(cls, visible, (IMP)PVHookSwitcherVisible, (IMP *)&gOrigSwitcherVisible); installedAny = YES; }
    else if (PVMethodEncoding(cls, visible, "c@:")) { MSHookMessageEx(cls, visible, (IMP)PVHookSwitcherVisible, (IMP *)&gOrigSwitcherVisible); installedAny = YES; }
    if (PVMethodEncoding(cls, frame, kTypeFrameForIndex)) { MSHookMessageEx(cls, frame, (IMP)PVHookFrameForIndex, (IMP *)&gOrigFrameForIndex); installedAny = YES; }
    if (PVMethodEncoding(cls, scale, kTypeScaleForIndex)) { MSHookMessageEx(cls, scale, (IMP)PVHookScaleForIndex, (IMP *)&gOrigScaleForIndex); installedAny = YES; }
    if (installedAny) NSLog(@"[PV native entry] Home reveal modifier hooks installed on %s", class_getName(cls));
    return installedAny;
}


// ---- 原版 hook 表（_PVInstallHooks 表 0xf4c60 起）中与上滑入口相关的类方法 ----
// 这些是原版真正挂的系统方法（由原版二进制 hook 表直接确认）。
// 注意：不擅改方法类型；MSHookMessageEx 不需要 type 匹配。
static id (*gOrigHGHandleGestureEvent)(id, SEL, id) = NULL;
static BOOL (*gOrigHGInMultitasking)(id, SEL, CGPoint, CGPoint) = NULL;
static void (*gOrigFSGBegan)(id, SEL, id) = NULL;
static void (*gOrigFSGChanged)(id, SEL, id) = NULL;
static void (*gOrigFSGEnded)(id, SEL, id) = NULL;

static id PVHookHGHandleGestureEvent(id self, SEL sel, id event) {
    id result = gOrigHGHandleGestureEvent ? gOrigHGHandleGestureEvent(self, sel, event) : nil;
    if (gState == PVNativeEntryArmed || gState == PVNativeEntryBegan) {
        PVObserveModifier(sel, 0.0);
    }
    return result;
}
static BOOL PVHookHGInMultitasking(id self, SEL sel, CGPoint location, CGPoint translation) {
    BOOL result = gOrigHGInMultitasking ? gOrigHGInMultitasking(self, sel, location, translation) : NO;
    if (gState == PVNativeEntryArmed) PVObserveModifier(sel, 0.0);
    return result;
}
static void PVHookFSGBegan(id self, SEL sel, id gesture) {
    if (gOrigFSGBegan) gOrigFSGBegan(self, sel, gesture);
    if (gState == PVNativeEntryArmed) PVObserveModifier(sel, 1.0);
}
static void PVHookFSGChanged(id self, SEL sel, id gesture) {
    if (gOrigFSGChanged) gOrigFSGChanged(self, sel, gesture);
}
static void PVHookFSGEnded(id self, SEL sel, id gesture) {
    if (gOrigFSGEnded) gOrigFSGEnded(self, sel, gesture);
}

static void PVInstallOriginalEntryHooks(void) {
    Class cls;
    cls = NSClassFromString(@"SBHomeGestureSwitcherModifier");
    if (cls) {
        MSHookMessageEx(cls, NSSelectorFromString(@"handleGestureEvent:"), (IMP)PVHookHGHandleGestureEvent, (IMP *)&gOrigHGHandleGestureEvent);
        MSHookMessageEx(cls, NSSelectorFromString(@"_inMultitaskingForLocation:translation:"), (IMP)PVHookHGInMultitasking, (IMP *)&gOrigHGInMultitasking);
    }
    cls = NSClassFromString(@"SBFluidSwitcherGestureManager");
    if (cls) {
        MSHookMessageEx(cls, NSSelectorFromString(@"_handleSwitcherPanGestureBegan:"), (IMP)PVHookFSGBegan, (IMP *)&gOrigFSGBegan);
        MSHookMessageEx(cls, NSSelectorFromString(@"_handleSwitcherPanGestureChanged:"), (IMP)PVHookFSGChanged, (IMP *)&gOrigFSGChanged);
        MSHookMessageEx(cls, NSSelectorFromString(@"_handleSwitcherPanGestureEnded:"), (IMP)PVHookFSGEnded, (IMP *)&gOrigFSGEnded);
    }
    PVLog([NSString stringWithFormat:@"pv143-original-entry-hooks installed clsHG=%d clsFSG=%d", NSClassFromString(@"SBHomeGestureSwitcherModifier")!=nil, NSClassFromString(@"SBFluidSwitcherGestureManager")!=nil]);
}

void PVNativeEntryInstallHooks(void) {
    if (gInstalled || ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    gInstalled = YES;
    Class parent = NSClassFromString(@"SBHomeScreenZoomSwitcherModifier");
    if (!parent) { NSLog(@"[PV native entry] Home reveal class unavailable"); return; }
    // 原版做法：动态创建 PVHomeRevealModifier，父类 SBHomeScreenZoomSwitcherModifier。
    Class reveal = objc_getClass("PVHomeRevealModifier");
    if (!reveal) {
        reveal = objc_allocateClassPair(parent, "PVHomeRevealModifier", 0);
        if (reveal) objc_registerClassPair(reveal);
    }
    // 失败关闭：只有方法编码匹配才挂钩；不完整的覆写绝不安装。
    BOOL any = PVInstallModifierHooks(parent);
    if (NSClassFromString(@"SBHomeToFullScreenCenterZoomSwitcherModifier"))
        any |= PVInstallModifierHooks(NSClassFromString(@"SBHomeToFullScreenCenterZoomSwitcherModifier"));
    if (NSClassFromString(@"SBFullScreenToHomeSystemApertureSwitcherModifier"))
        any |= PVInstallModifierHooks(NSClassFromString(@"SBFullScreenToHomeSystemApertureSwitcherModifier"));
    if (!any) NSLog(@"[PV native entry] Home reveal overrides unavailable; no hooks installed.");
    PVInstallOriginalEntryHooks();
}

static int PVArmedRetries = 0;
BOOL PVNativeEntryArm(void) {
    if (!NSThread.isMainThread) return NO;
    PVNativeEntryInstallHooks();
    if (!gOrigSwitcherVisible && !gOrigHGHandleGestureEvent) {
        PVLog(@"pv-entry-arm-failed-no-compatible-home-modifier");
        return NO;
    }
    if (PVSystemDeviceLocked() || PVSystemSplitInterruptionActive()) {
        PVLog([NSString stringWithFormat:@"pv-entry-arm-deferred locked=%d interruption=%d", PVSystemDeviceLocked()?1:0, PVSystemSplitInterruptionActive()?1:0]);
        if (PVArmedRetries < 100) {
            PVArmedRetries++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!PVNativeEntryIsArmed()) PVNativeEntryArm();
            });
        }
        return NO;
    }
    PVArmedRetries = 0;
    gState = PVNativeEntryArmed;
    gBeganAt = 0;
    PVLog(@"pv-entry-session-armed-native-home-transition");
    return YES;
}
void PVNativeEntryDisarm(void) {
    gState = PVNativeEntryIdle;
    gBeganAt = 0;
}
BOOL PVNativeEntryIsArmed(void) {
    return gState == PVNativeEntryArmed || gState == PVNativeEntryBegan;
}
BOOL PVNativeEntryHooksReady(void) {
    return gOrigSwitcherVisible != NULL || gOrigHGHandleGestureEvent != NULL;
}
