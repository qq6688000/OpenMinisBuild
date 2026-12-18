#pragma once
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// r601 场景保活层。
// 移植自 PanoramicView 1.2.7 的挂起控制机制：
//   1) FBScene -updateSettings:withTransitionContext:completion: 单一总闸，重写成对场景的 settings；
//   2) UIApplicationSceneDeactivationAssertion 按 bundle 建断言字典，控制“谁算前台”；
//   3) SBDeviceApplicationSceneHandle -saveSuspendSnapshot: 对成对场景直接短路，不冻结挂起快照；
//   4) -isLayoutRoleKillable:inAppLayout:atIndex: 只在 primary 角色放行，避免关一侧连带杀另一侧。
// 任何一步签名不符或抛异常都只降级，不崩 SpringBoard。

FOUNDATION_EXPORT BOOL PVSceneKeeperInstall(void);
FOUNDATION_EXPORT void PVSceneKeeperBeginKeepingPair(NSArray<NSString *> *bundleIDs);
FOUNDATION_EXPORT void PVSceneKeeperEndKeepingPair(void);
FOUNDATION_EXPORT BOOL PVSceneKeeperIsKeepingBundle(NSString *bundleID);
FOUNDATION_EXPORT BOOL PVSceneKeeperIsKeeping(void);
// 供 FBScene 总闸调用；不属于保活对象时原样返回 proposed。
FOUNDATION_EXPORT id PVSceneKeeperSettingsForScene(id scene, id proposedSettings);
FOUNDATION_EXPORT NSString *PVSceneKeeperDiagnostics(void);

NS_ASSUME_NONNULL_END
