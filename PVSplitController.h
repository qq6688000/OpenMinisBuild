#pragma once
#import <UIKit/UIKit.h>
#if (!defined(__arm64e__) || !__has_feature(ptrauth_calls)) && !defined(PV_ARM64E_HEADER_ONLY)
#error This target requires genuine Apple arm64e pointer-authentication support.
#endif
FOUNDATION_EXPORT void PVLog(NSString *stage);
FOUNDATION_EXPORT void PVSetOverlayKeyFocus(BOOL focus);
FOUNDATION_EXPORT void PVSetSplitPresentationActive(BOOL active);
FOUNDATION_EXPORT BOOL PVSplitPresentationIsActive(void);
FOUNDATION_EXPORT void PVSetOverlayPassThrough(BOOL passThrough);
FOUNDATION_EXPORT void PVSetSplitKeyboardVisible(BOOL visible);
// R5.25: system overlays and Home gestures pause scene writes, never suppress iOS gestures.
FOUNDATION_EXPORT BOOL PVSystemSplitInterruptionActive(void);
FOUNDATION_EXPORT BOOL PVSystemDeviceLocked(void);
// R5.12: pollable, throttled keyboard/full-screen trace for on-device diagnosis.
FOUNDATION_EXPORT void PVKeyboardDiagTrace(BOOL fullScreen, NSInteger pane, NSInteger focused, CGRect keyboardFrame, CGRect frameA, CGRect frameB);
// R5.57: orientation belongs to the dedicated overlay window, not SBWindowScene.
@protocol PVWindowOrientationHost <NSObject>
- (BOOL)pv_requestInterfaceOrientation:(UIInterfaceOrientation)orientation;
- (UIInterfaceOrientation)pv_effectiveInterfaceOrientation;
- (BOOL)pv_hasOrientationOverride;
- (void)pv_restoreInterfaceOrientation;
@end
@interface PVSplitController : UIViewController
- (void)openPanel;
- (void)stopPair;
// r601：原生上滑入口，由 PVNativeGestureEntry 在越过中线松手时调用。
- (void)beginNativeEntryWithFirstBundleID:(NSString *)firstBundleID;
// r601：隐藏悬浮球，入口交给原生手势。
- (void)hideFloatingLauncher;
@end
