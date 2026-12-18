#import "PVSceneKeeper.h"
#import "PVSplitController.h"
#import <objc/message.h>
#import <objc/runtime.h>

// Substrate：与 PanoramicView 一样只用这两个入口，不链接私有 framework。
extern void MSHookFunction(void *symbol, void *replace, void **result);
extern void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *result);

static NSMutableSet<NSString *> *PVKeeperBundles;
static NSMutableDictionary<NSString *, id> *PVKeeperAssertions;
static NSMutableDictionary<NSString *, NSNumber *> *PVKeeperAcquireFailures;
static BOOL PVKeeperInstalled;
static BOOL PVKeeperKillableEnabled;
static NSUInteger PVKeeperGateRewrites;
static NSUInteger PVKeeperGatePasses;
static NSUInteger PVKeeperSuspendBlocked;
static id (*PVKeeperOrigUpdateSettings)(id, SEL, id, id, id);
static void (*PVKeeperOrigSaveSuspend)(id, SEL, id);

#pragma mark - 私有消息

static BOOL PVKeeperResponds(id target, NSString *name) {
 return target && [target respondsToSelector:NSSelectorFromString(name)];
}

static id PVKeeperSend(id target, NSString *name) {
 SEL selector = NSSelectorFromString(name);
 if (!target || ![target respondsToSelector:selector]) return nil;
 return ((id (*)(id, SEL))objc_msgSend)(target, selector);
}

static BOOL PVKeeperBool(id target, NSString *name) {
 SEL selector = NSSelectorFromString(name);
 if (!target || ![target respondsToSelector:selector]) return NO;
 return ((BOOL (*)(id, SEL))objc_msgSend)(target, selector);
}

static NSString *PVKeeperString(id target, NSString *name) {
 id value = PVKeeperSend(target, name);
 return [value isKindOfClass:NSString.class] ? value : nil;
}

// 方法签名校验：类型串与参数个数都必须对上，否则宁可不 hook。
static BOOL PVKeeperMethodMatches(Class cls, NSString *selectorName, const char *types) {
 SEL selector = NSSelectorFromString(selectorName);
 Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
 if (!method) return NO;
 const char *actual = method_getTypeEncoding(method);
 if (!actual) return NO;
 NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:actual];
 NSMethodSignature *wanted = [NSMethodSignature signatureWithObjCTypes:types];
 return signature && wanted && signature.numberOfArguments == wanted.numberOfArguments &&
        strcmp(signature.methodReturnType, wanted.methodReturnType) == 0;
}

#pragma mark - 场景 → bundle

// FBScene 的 identifier 对应用场景就是 bundle id；再退回 clientProcess。
static NSString *PVKeeperSceneBundleID(id scene) {
 if (!scene) return nil;
 @try {
  NSString *identifier = PVKeeperString(scene, @"identifier");
  id client = PVKeeperSend(scene, @"clientProcess");
  NSString *bundle = client ? PVKeeperString(client, @"bundleIdentifier") : nil;
  if (bundle.length) return bundle;
  if (identifier.length && [identifier containsString:@"."]) return identifier;
  NSString *settingsBundle = PVKeeperString(PVKeeperSend(scene, @"settings"), @"applicationIdentifier");
  return settingsBundle;
 } @catch (NSException *exception) {
  PVLog([@"r601-scene-bundle-exception:" stringByAppendingString:exception.name]);
  return nil;
 }
}

BOOL PVSceneKeeperIsKeeping(void) { return PVKeeperBundles.count > 0; }

BOOL PVSceneKeeperIsKeepingBundle(NSString *bundleID) {
 return bundleID.length && [PVKeeperBundles containsObject:bundleID];
}

#pragma mark - 去激活断言

// UIApplicationSceneDeactivationAssertion：理由自拟，谓词按 bundle 过滤。
// 拿不到管理器或签名不符时只记录，不影响 settings 总闸。
static void PVKeeperAcquireAssertion(NSString *bundleID) {
 if (!bundleID.length || PVKeeperAssertions[bundleID]) return;
 @try {
  id manager = nil;
  Class managerClass = NSClassFromString(@"UIApplicationSceneDeactivationManager");
  if (managerClass) manager = PVKeeperSend(managerClass, @"sharedInstance");
  if (!manager) {
   id application = UIApplication.sharedApplication;
   id sceneManager = PVKeeperSend(application, @"sceneManager");
   manager = sceneManager ? PVKeeperSend(sceneManager, @"sceneDeactivationManager") : nil;
  }
  if (!manager) {
   PVKeeperAcquireFailures[bundleID] = @(PVKeeperAcquireFailures[bundleID].unsignedIntegerValue + 1);
   PVLog(@"r601-assertion-manager-unavailable");
   return;
  }
  NSString *reason = [NSString stringWithFormat:@"PVPair member kept behind: %@", bundleID];
  id assertion = ((id (*)(id, SEL, id))objc_msgSend)(manager, NSSelectorFromString(@"newAssertionWithReason:"), reason);
  if (!assertion) { PVLog(@"r601-assertion-create-failed"); return; }
  // 谓词只对目标 bundle 的 scene 返回 YES，其余场景保持系统原判断。
  id predicate = ^BOOL(id context) {
   @try {
    id scene = PVKeeperResponds(context, @"scene") ? PVKeeperSend(context, @"scene") : context;
    return [PVKeeperSceneBundleID(scene) isEqualToString:bundleID];
   } @catch (NSException *exception) { return NO; }
  };
  SEL acquire = NSSelectorFromString(@"acquireWithPredicate:transitionContext:");
  if ([assertion respondsToSelector:acquire]) {
   ((void (*)(id, SEL, id, id))objc_msgSend)(assertion, acquire, predicate, nil);
  } else if ([assertion respondsToSelector:NSSelectorFromString(@"acquire")]) {
   ((void (*)(id, SEL))objc_msgSend)(assertion, NSSelectorFromString(@"acquire"));
  } else {
   PVLog(@"r601-assertion-acquire-abi-unavailable");
   return;
  }
  PVKeeperAssertions[bundleID] = assertion;
  PVLog([NSString stringWithFormat:@"r601-assertion-acquired bundle=%@", bundleID]);
 } @catch (NSException *exception) {
  PVLog([@"r601-assertion-exception:" stringByAppendingString:exception.name]);
 }
}

static void PVKeeperReleaseAssertion(NSString *bundleID) {
 id assertion = bundleID ? PVKeeperAssertions[bundleID] : nil;
 if (!assertion) return;
 [PVKeeperAssertions removeObjectForKey:bundleID];
 @try {
  if ([assertion respondsToSelector:NSSelectorFromString(@"relinquish")])
   ((void (*)(id, SEL))objc_msgSend)(assertion, NSSelectorFromString(@"relinquish"));
 } @catch (NSException *exception) {
  PVLog([@"r601-assertion-release-exception:" stringByAppendingString:exception.name]);
 }
}

#pragma mark - settings 总闸

id PVSceneKeeperSettingsForScene(id scene, id proposedSettings) {
 if (!proposedSettings) return proposedSettings;
 if (!PVSceneKeeperIsKeeping()) return proposedSettings;
 NSString *bundleID = PVKeeperSceneBundleID(scene);
 if (!PVSceneKeeperIsKeepingBundle(bundleID)) return proposedSettings;
 PVKeeperGatePasses++;
 @try {
  BOOL foreground = PVKeeperBool(proposedSettings, @"isForeground");
  if (!foreground) {
   // 系统要把它压到后台：这正是原版 drop 的场景，我们改成保持前台。
   if (PVKeeperResponds(proposedSettings, @"setForeground:"))
    ((void (*)(id, SEL, BOOL))objc_msgSend)(proposedSettings, NSSelectorFromString(@"setForeground:"), YES);
   else
    [proposedSettings setValue:@YES forKey:@"foreground"];
   PVKeeperGateRewrites++;
   PVLog([NSString stringWithFormat:@"r601-gate-force-foreground bundle=%@", bundleID]);
  }
  // 补一个自定义去激活理由，让 UIKit 知道这是分屏另一半，而不是“被遮挡的后台”。
  NSNumber *reasons = nil;
  @try { reasons = [proposedSettings valueForKey:@"deactivationReasons"]; } @catch (NSException *exception) { reasons = nil; }
  if ([reasons isKindOfClass:NSNumber.class] && (reasons.unsignedIntegerValue & 0x10000) == 0) {
   unsigned long long merged = reasons.unsignedLongLongValue | 0x10000;
   @try { [proposedSettings setValue:@(merged) forKey:@"deactivationReasons"]; }
   @catch (NSException *exception) { PVLog(@"r601-gate-reason-key-unavailable"); }
  }
  PVKeeperAcquireAssertion(bundleID);
  return proposedSettings;
 } @catch (NSException *exception) {
  PVLog([@"r601-gate-exception:" stringByAppendingString:exception.name]);
  return proposedSettings;
 }
}

static id PVKeeperHookUpdateSettings(id self, SEL _cmd, id settings, id context, id completion) {
 if (![NSThread isMainThread] || !PVKeeperOrigUpdateSettings)
  return PVKeeperOrigUpdateSettings(self, _cmd, settings, context, completion);
 return PVKeeperOrigUpdateSettings(self, _cmd, PVSceneKeeperSettingsForScene(self, settings), context, completion);
}

#pragma mark - 挂起快照

static void PVKeeperHookSaveSuspendSnapshot(id self, SEL _cmd, id snapshot) {
 @try {
  id scene = PVKeeperSend(self, @"sceneIfExists");
  if (scene && PVSceneKeeperIsKeepingBundle(PVKeeperSceneBundleID(scene))) {
   PVKeeperSuspendBlocked++;
   PVLog(@"r601-suspend-snapshot-blocked");
   return;
  }
 } @catch (NSException *exception) {
  PVLog([@"r601-suspend-snapshot-exception:" stringByAppendingString:exception.name]);
 }
 if (PVKeeperOrigSaveSuspend) PVKeeperOrigSaveSuspend(self, _cmd, snapshot);
}

#pragma mark - 杀进程裁决

static BOOL (*PVKeeperOrigKillable)(id, SEL, long long, id, unsigned long long);

static BOOL PVKeeperHookKillable(id self, SEL _cmd, long long role, id layout, unsigned long long index) {
 // 只接管 primary 角色（role == 1）：分屏成员走系统正常退出，另一侧不受牵连。
 if (role == 1 && PVKeeperInstalled && PVSceneKeeperIsKeeping() && PVKeeperOrigKillable) {
  PVLog(@"r601-killable-primary-allowed");
  return YES;
 }
 return PVKeeperOrigKillable ? PVKeeperOrigKillable(self, _cmd, role, layout, index) : NO;
}

#pragma mark - 安装

BOOL PVSceneKeeperInstall(void) {
 if (PVKeeperInstalled) return YES;
 PVKeeperBundles = [NSMutableSet new];
 PVKeeperAssertions = [NSMutableDictionary new];
 PVKeeperAcquireFailures = [NSMutableDictionary new];

 // 1) FBScene settings 总闸
 Class sceneClass = NSClassFromString(@"FBScene");
 NSString *updateSelector = @"updateSettings:withTransitionContext:completion:";
 if (PVKeeperMethodMatches(sceneClass, updateSelector, "v@:@@@?")) {
  MSHookMessageEx(sceneClass, NSSelectorFromString(updateSelector),
                  (IMP)PVKeeperHookUpdateSettings, (IMP *)&PVKeeperOrigUpdateSettings);
  PVLog(@"r601-gate-installed");
 } else {
  PVLog(@"r601-gate-abi-unavailable");
 }

 // 2) 挂起快照短路
 Class handleClass = NSClassFromString(@"SBDeviceApplicationSceneHandle");
 if (PVKeeperMethodMatches(handleClass, @"saveSuspendSnapshot:", "v@:@")) {
  MSHookMessageEx(handleClass, NSSelectorFromString(@"saveSuspendSnapshot:"),
                  (IMP)PVKeeperHookSaveSuspendSnapshot, (IMP *)&PVKeeperOrigSaveSuspend);
  PVLog(@"r601-suspend-snapshot-installed");
 } else {
  PVLog(@"r601-suspend-snapshot-abi-unavailable");
 }

 // 3) 杀进程裁决（PanoramicView 用 MSHookFunction 直接换 IMP，这里保持一致）
 Class deckClass = NSClassFromString(@"SBDeckSwitcherModifier");
 SEL killable = NSSelectorFromString(@"isLayoutRoleKillable:inAppLayout:atIndex:");
 if (PVKeeperMethodMatches(deckClass, @"isLayoutRoleKillable:inAppLayout:atIndex:", "B@:q@Q")) {
  Method method = class_getInstanceMethod(deckClass, killable);
  if (method) {
   MSHookFunction((void *)method_getImplementation(method), (void *)PVKeeperHookKillable, (void **)&PVKeeperOrigKillable);
   PVKeeperKillableEnabled = PVKeeperOrigKillable != NULL;
   PVLog(@"r601-killable-installed");
  }
 }
 if (!PVKeeperKillableEnabled) PVLog(@"r601-killable-abi-unavailable");

 PVKeeperInstalled = YES;
 PVLog(@"r601-scene-keeper-ready");
 return YES;
}

void PVSceneKeeperBeginKeepingPair(NSArray<NSString *> *bundleIDs) {
 if (!PVKeeperInstalled) PVSceneKeeperInstall();
 [PVKeeperBundles removeAllObjects];
 for (NSString *bundle in bundleIDs) if (bundle.length) [PVKeeperBundles addObject:bundle];
 PVLog([NSString stringWithFormat:@"r601-keep-begin count=%lu bundles=%@", (unsigned long)PVKeeperBundles.count,
        [PVKeeperBundles.allObjects componentsJoinedByString:@","]]);
 for (NSString *bundle in PVKeeperBundles.allObjects) PVKeeperAcquireAssertion(bundle);
}

void PVSceneKeeperEndKeepingPair(void) {
 NSUInteger count = PVKeeperBundles.count;
 for (NSString *bundle in PVKeeperBundles.allObjects) PVKeeperReleaseAssertion(bundle);
 [PVKeeperBundles removeAllObjects];
 PVLog([NSString stringWithFormat:@"r601-keep-end released=%lu gate=%lu/%lu suspend=%lu", (unsigned long)count,
        (unsigned long)PVKeeperGateRewrites, (unsigned long)PVKeeperGatePasses, (unsigned long)PVKeeperSuspendBlocked]);
}

NSString *PVSceneKeeperDiagnostics(void) {
 return [NSString stringWithFormat:@"keep=%lu assertions=%lu gate=%lu/%lu suspend=%lu killable=%d",
          (unsigned long)PVKeeperBundles.count, (unsigned long)PVKeeperAssertions.count,
          (unsigned long)PVKeeperGateRewrites, (unsigned long)PVKeeperGatePasses,
          (unsigned long)PVKeeperSuspendBlocked, PVKeeperKillableEnabled];
}
