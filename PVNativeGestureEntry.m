#import "PVNativeGestureEntry.h"
#import "PVSplitController.h"
#import <objc/message.h>
#import <objc/runtime.h>

extern void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *result);

typedef NS_ENUM(NSInteger, PVNativeEntryState) {
 PVNativeEntryStateIdle = 0,
 PVNativeEntryStateArmed,
 PVNativeEntryStateCommitted
};

static BOOL PVEntryInstalled;
static BOOL PVEntryEnabled = YES;
static PVNativeEntryState PVEntryState = PVNativeEntryStateIdle;
static PVNativeEntryHandler PVEntryHandler;
static id PVEntryGesture;
static id PVEntryManager;
static CGPoint PVEntryStartPoint;
static CGSize PVEntryWindowSize;
static NSTimeInterval PVEntryBeganAt;
static BOOL PVEntrySystemMultitasking;
static NSUInteger PVEntryArms;
static NSUInteger PVEntryCommits;
static NSUInteger PVEntryCancels;
static NSTimeInterval PVEntryCooldownUntil;
static BOOL PVEntryMultitaskingHookReady;

// 阈值全部对齐原版：越过屏幕中线松手、1.5s 内完成。
static const CGFloat PVEntryCommitRatio = 0.50;
static const NSTimeInterval PVEntryCommitWindow = 1.5;

static void (*PVEntryOrigBegan)(id, SEL, id);
static void (*PVEntryOrigChanged)(id, SEL, id);
static void (*PVEntryOrigEnded)(id, SEL, id);
static id (*PVEntryOrigHandleEvent)(id, SEL, id);
static BOOL (*PVEntryOrigInMultitasking)(id, SEL, CGPoint, CGPoint);
static id (*PVEntryOrigCurrentEvent)(id, SEL, id);
static void (*PVEntryOrigDidComplete)(id, SEL);

#pragma mark - 私有消息

static id PVEntrySend(id target, NSString *name) {
 SEL selector = NSSelectorFromString(name);
 if (!target || ![target respondsToSelector:selector]) return nil;
 return ((id (*)(id, SEL))objc_msgSend)(target, selector);
}

static BOOL PVEntryMethodMatches(Class cls, NSString *selectorName, const char *types) {
 Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selectorName)) : NULL;
 if (!method) return NO;
 const char *actual = method_getTypeEncoding(method);
 if (!actual) return NO;
 NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:actual];
 NSMethodSignature *wanted = [NSMethodSignature signatureWithObjCTypes:types];
 return signature && wanted && signature.numberOfArguments == wanted.numberOfArguments &&
        strcmp(signature.methodReturnType, wanted.methodReturnType) == 0;
}

static BOOL PVEntryInstallMethod(Class cls, NSString *selectorName, const char *types, IMP replacement, IMP *original) {
 if (!PVEntryMethodMatches(cls, selectorName, types)) {
  PVLog([NSString stringWithFormat:@"r601-entry-abi-unavailable cls=%@ sel=%@", NSStringFromClass(cls), selectorName]);
  return NO;
 }
 MSHookMessageEx(cls, NSSelectorFromString(selectorName), replacement, original);
 return YES;
}

#pragma mark - 前台应用

static NSString *PVEntryBundleFromLayout(id layout) {
 @try {
  NSArray *items = PVEntrySend(layout, @"allItems");
  if (![items isKindOfClass:NSArray.class]) items = PVEntrySend(layout, @"items");
  if (![items isKindOfClass:NSArray.class] || !items.count) return nil;
  for (id item in items) {
   id bundle = PVEntrySend(item, @"bundleIdentifier");
   if ([bundle isKindOfClass:NSString.class] && [bundle containsString:@"."]) return bundle;
   bundle = PVEntrySend(item, @"uniqueIdentifier");
   if ([bundle isKindOfClass:NSString.class] && [bundle containsString:@"."]) return bundle;
  }
 } @catch (NSException *exception) {
  PVLog([@"r601-entry-layout-exception:" stringByAppendingString:exception.name]);
 }
 return nil;
}

// 1) 手势事务里的 selectedAppLayout（原版路径）；2) 前台 active scene 的 FBScene。
static NSString *PVEntryForegroundBundle(void) {
 @try {
  id manager = PVEntryManager;
  id transaction = PVEntrySend(manager, @"activeGestureTransaction");
  NSString *bundle = transaction ? PVEntryBundleFromLayout(PVEntrySend(transaction, @"selectedAppLayout")) : nil;
  if (bundle.length) return bundle;
 } @catch (NSException *exception) {
  PVLog([@"r601-entry-transaction-exception:" stringByAppendingString:exception.name]);
 }
 @try {
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
   if (![scene isKindOfClass:UIWindowScene.class]) continue;
   if (scene.activationState != UISceneActivationStateForegroundActive) continue;
   id fbsScene = nil;
   @try { fbsScene = [scene valueForKey:@"_scene"]; } @catch (NSException *exception) { fbsScene = nil; }
   if (!fbsScene) continue;
   id client = PVEntrySend(fbsScene, @"clientProcess");
   id bundle = client ? PVEntrySend(client, @"bundleIdentifier") : nil;
   if ([bundle isKindOfClass:NSString.class] && [bundle containsString:@"."]) return bundle;
  }
 } @catch (NSException *exception) {
  PVLog([@"r601-entry-scene-exception:" stringByAppendingString:exception.name]);
 }
 return nil;
}

#pragma mark - 状态机

static void PVEntryReset(NSString *reason) {
 if (PVEntryState != PVNativeEntryStateIdle)
  PVLog([NSString stringWithFormat:@"r601-entry-reset state=%ld reason=%@", (long)PVEntryState, reason]);
 PVEntryState = PVNativeEntryStateIdle;
 PVEntryGesture = nil;
 PVEntryManager = nil;
 PVEntrySystemMultitasking = NO;
 PVEntryStartPoint = CGPointZero;
 PVEntryWindowSize = CGSizeZero;
 PVEntryBeganAt = 0;
}

static void PVEntryBegin(id manager, id gesture) {
 if (!PVEntryEnabled || PVEntryState != PVNativeEntryStateIdle) return;
 if (!PVEntryHandler) return;
 if (PVSystemDeviceLocked() || PVSystemSplitInterruptionActive()) return;
 // r602：分屏展示期间和冷却期内一律不接管，避免把系统的 Home 转场顶掉。
 if (PVSplitPresentationIsActive()) return;
 if (NSProcessInfo.processInfo.systemUptime < PVEntryCooldownUntil) return;
 UIView *view = nil;
 @try { view = [(UIGestureRecognizer *)gesture view]; } @catch (NSException *exception) { view = nil; }
 if (!view) return;
 PVEntryGesture = gesture;
 PVEntryManager = manager;
 PVEntryStartPoint = [(UIGestureRecognizer *)gesture locationInView:view];
 PVEntryWindowSize = view.bounds.size;
 PVEntryBeganAt = NSProcessInfo.processInfo.systemUptime;
 PVEntrySystemMultitasking = NO;
 PVEntryState = PVNativeEntryStateArmed;
 PVEntryArms++;
 PVLog([NSString stringWithFormat:@"r601-entry-armed start=%@ size=%@", NSStringFromCGPoint(PVEntryStartPoint),
        NSStringFromCGSize(PVEntryWindowSize)]);
}

static BOOL PVEntryPassedThreshold(id gesture) {
 UIView *view = nil;
 @try { view = [(UIGestureRecognizer *)gesture view]; } @catch (NSException *exception) { view = nil; }
 if (!view || PVEntryWindowSize.height <= 1) return NO;
 CGPoint point = [(UIGestureRecognizer *)gesture locationInView:view];
 CGFloat upward = PVEntryStartPoint.y - point.y;
 return upward > PVEntryWindowSize.height * PVEntryCommitRatio;
}

static void PVEntryCommit(id gesture) {
 NSString *bundle = PVEntryForegroundBundle();
 if (!bundle.length) {
  PVLog(@"r601-entry-commit-no-foreground-bundle");
  PVEntryCancels++;
  PVEntryReset(@"no-bundle");
  return;
 }
 PVNativeEntryHandler handler = PVEntryHandler;
 BOOL accepted = handler ? handler(bundle, @"swipe-up-past-midline") : NO;
 PVLog([NSString stringWithFormat:@"r601-entry-commit bundle=%@ accepted=%d multitasking=%d elapsed=%.2f",
        bundle, accepted, PVEntrySystemMultitasking, NSProcessInfo.processInfo.systemUptime - PVEntryBeganAt]);
 if (accepted) PVEntryCommits++; else PVEntryCancels++;
 PVEntryCooldownUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
 PVEntryReset(@"committed");
}

static void PVEntryEvaluateEnd(id gesture) {
 if (PVEntryState == PVNativeEntryStateIdle) return;
 NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - PVEntryBeganAt;
 if (elapsed > PVEntryCommitWindow) {
  PVLog([NSString stringWithFormat:@"r602-entry-cancel-timeout elapsed=%.2f", elapsed]);
  PVEntryCancels++;
  PVEntryCooldownUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
  PVEntryReset(@"timeout");
  return;
 }
 if (!PVEntryPassedThreshold(gesture)) {
  PVLog(@"r602-entry-cancel-below-midline");
  PVEntryCancels++;
  PVEntryCooldownUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
  PVEntryReset(@"below-midline");
  return;
 }
 // r602：没有系统多任务信号就绝不提交——普通上划必须照常回桌面。
 // 只有该版本不存在 _inMultitaskingForLocation:translation: 时才退回"按住 0.3s"判据。
 BOOL multitasking = PVEntrySystemMultitasking || (!PVEntryMultitaskingHookReady && elapsed >= 0.30);
 if (!multitasking) {
  PVLog([NSString stringWithFormat:@"r602-entry-cancel-no-multitasking hookReady=%d elapsed=%.2f", PVEntryMultitaskingHookReady, elapsed]);
  PVEntryCancels++;
  PVEntryCooldownUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
  PVEntryReset(@"no-multitasking");
  return;
 }
 PVEntryState = PVNativeEntryStateCommitted;
 PVEntryCommit(gesture);
}

#pragma mark - hook

static void PVEntryHookBegan(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigBegan) PVEntryOrigBegan(self, _cmd, gesture);
 PVEntryBegin(self, gesture);
}

static void PVEntryHookChanged(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigChanged) PVEntryOrigChanged(self, _cmd, gesture);
 if (PVEntryState == PVNativeEntryStateArmed && PVEntryPassedThreshold(gesture)) {
  PVEntryState = PVNativeEntryStateCommitted;
  PVLog(@"r601-entry-crossed-midline");
 }
}

static void PVEntryHookEnded(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigEnded) PVEntryOrigEnded(self, _cmd, gesture);
 PVEntryEvaluateEnd(gesture);
}

static id PVEntryHookHandleEvent(id self, SEL _cmd, id event) {
 id result = PVEntryOrigHandleEvent ? PVEntryOrigHandleEvent(self, _cmd, event) : event;
 // 系统 Switcher Modifier 认了这次手势才继续，否则只记账不提交。
 if (PVEntryState == PVNativeEntryStateArmed && event) PVEntrySystemMultitasking = result != nil;
 return result;
}

static BOOL PVEntryHookInMultitasking(id self, SEL _cmd, CGPoint location, CGPoint translation) {
 BOOL original = PVEntryOrigInMultitasking ? PVEntryOrigInMultitasking(self, _cmd, location, translation) : NO;
 if (original && PVEntryState == PVNativeEntryStateArmed) {
  PVEntrySystemMultitasking = YES;
  PVLog([NSString stringWithFormat:@"r601-entry-native-multitasking loc=%@ trans=%@", NSStringFromCGPoint(location),
         NSStringFromCGPoint(translation)]);
 }
 return original;
}

static id PVEntryHookCurrentEvent(id self, SEL _cmd, id gesture) {
 id event = PVEntryOrigCurrentEvent ? PVEntryOrigCurrentEvent(self, _cmd, gesture) : nil;
 if (event) PVLog(@"r601-entry-current-gesture-event");
 return event;
}

static void PVEntryHookDidComplete(id self, SEL _cmd) {
 if (PVEntryOrigDidComplete) PVEntryOrigDidComplete(self, _cmd);
 if (PVEntryState != PVNativeEntryStateIdle) {
  PVLog([NSString stringWithFormat:@"r601-entry-transaction-completed state=%ld", (long)PVEntryState]);
  PVEntryReset(@"transaction-completed");
 }
}

#pragma mark - 对外

BOOL PVNativeGestureEntryInstall(void) {
 if (PVEntryInstalled) return YES;
 // r604：救命开关。存在这个文件就完全不碰系统手势。
 // r605：默认关闭。只有存在 enable-entry 文件才装，避免"装了就不能上划"的死循环。
 if (![NSFileManager.defaultManager fileExistsAtPath:@"/var/mobile/Library/PVRebuild/enable-entry"]) {
  PVLog(@"r605-entry-off-by-default");
  return NO;
 }
 if ([NSFileManager.defaultManager fileExistsAtPath:@"/var/mobile/Library/PVRebuild/disable-entry"]) {
  PVLog(@"r604-entry-disabled-by-panic-file");
  return NO;
 }
 NSUInteger installed = 0;

 Class modifierClass0 = NSClassFromString(@"SBHomeGestureSwitcherModifier");
 if (!PVEntryInstallMethod(modifierClass0, @"_inMultitaskingForLocation:translation:", "B@:{CGPoint=dd}{CGPoint=dd}",
                           (IMP)PVEntryHookInMultitasking, (IMP *)&PVEntryOrigInMultitasking)) {
  PVLog(@"r604-entry-refused-no-multitasking-hook");
  return NO;
 }
 installed++;
 PVEntryMultitaskingHookReady = YES;
 Class managerClass = NSClassFromString(@"SBFluidSwitcherGestureManager");
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureBegan:", "v@:@", (IMP)PVEntryHookBegan, (IMP *)&PVEntryOrigBegan)) installed++;
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureChanged:", "v@:@", (IMP)PVEntryHookChanged, (IMP *)&PVEntryOrigChanged)) installed++;
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureEnded:", "v@:@", (IMP)PVEntryHookEnded, (IMP *)&PVEntryOrigEnded)) installed++;

 Class modifierClass = NSClassFromString(@"SBHomeGestureSwitcherModifier");
 if (PVEntryInstallMethod(modifierClass, @"handleGestureEvent:", "@@:@", (IMP)PVEntryHookHandleEvent, (IMP *)&PVEntryOrigHandleEvent)) installed++;

 Class transactionClass = NSClassFromString(@"SBFluidSwitcherGestureWorkspaceTransaction");
 if (PVEntryInstallMethod(transactionClass, @"_currentGestureEventForGesture:", "@@:@", (IMP)PVEntryHookCurrentEvent, (IMP *)&PVEntryOrigCurrentEvent)) installed++;
 if (PVEntryInstallMethod(transactionClass, @"_didComplete", "v@:", (IMP)PVEntryHookDidComplete, (IMP *)&PVEntryOrigDidComplete)) installed++;

 PVEntryInstalled = installed > 0;
 PVLog([NSString stringWithFormat:@"r602-native-entry-installed count=%lu multitasking=%d", (unsigned long)installed, PVEntryMultitaskingHookReady]);
 return PVEntryInstalled;
}

void PVNativeGestureEntrySetHandler(PVNativeEntryHandler handler) {
 PVEntryHandler = [handler copy];
 PVLog([NSString stringWithFormat:@"r601-entry-handler-set present=%d", handler != nil]);
}

void PVNativeGestureEntrySetEnabled(BOOL enabled) {
 PVEntryEnabled = enabled;
 if (!enabled) PVEntryReset(@"disabled");
 PVLog([NSString stringWithFormat:@"r601-entry-enabled=%d", enabled]);
}

BOOL PVNativeGestureEntryIsEnabled(void) { return PVEntryEnabled; }

NSString *PVNativeGestureEntryStatus(void) {
 return [NSString stringWithFormat:@"enabled=%d state=%ld arms=%lu commits=%lu cancels=%lu multitasking=%d",
          PVEntryEnabled, (long)PVEntryState, (unsigned long)PVEntryArms, (unsigned long)PVEntryCommits,
          (unsigned long)PVEntryCancels, PVEntrySystemMultitasking];
}
