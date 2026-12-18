#pragma once
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// r601 原生手势入口。
// 移植自 PanoramicView 1.2.7：不自己装 recognizer，接管系统的 App Switcher 手势回调，
// 越过屏幕中线并松手才提交，提交后把前台应用交给上层（PVSplitController）配第二个应用。
//   SBFluidSwitcherGestureManager -_handleSwitcherPanGestureBegan/Changed/Ended:
//   SBHomeGestureSwitcherModifier -handleGestureEvent: / -_inMultitaskingForLocation:translation:
//   SBFluidSwitcherGestureWorkspaceTransaction -_currentGestureEventForGesture: / -_didComplete
// 系统手势全程不被取消；未提交时原样放行。

typedef BOOL (^PVNativeEntryHandler)(NSString *firstBundleID, NSString *reason);

FOUNDATION_EXPORT BOOL PVNativeGestureEntryInstall(void);
FOUNDATION_EXPORT void PVNativeGestureEntrySetHandler(PVNativeEntryHandler handler);
FOUNDATION_EXPORT void PVNativeGestureEntrySetEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL PVNativeGestureEntryIsEnabled(void);
FOUNDATION_EXPORT NSString *PVNativeGestureEntryStatus(void);

NS_ASSUME_NONNULL_END
