#import "PVNativeGestureEntry.h"
#import "PVSplitController.h"
#import <objc/message.h>
#import <objc/runtime.h>

extern void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *result);

// r606 入口：只在系统转场**提交之后**动手。
// 与 v0.1.5~v0.1.9 的根本区别：
//   旧版在 pan began/changed 阶段判定并抢占，和系统的 Home 手势抢同一个状态机；
//   本版三个观察点全部只读（记录起点/终点/时间），提交完成才开分屏，绝不改变手势结果。

typedef NS_ENUM(NSInteger, PVNativeEntryState) {
 PVNativeEntryStateIdle = 0,
 PVNativeEntryStateTracking
};

static BOOL PVEntryInstalled;
static BOOL PVEntryEnabled = YES;
static PVNativeEntryState PVEntryState = PVNativeEntryStateIdle;
static PVNativeEntryHandler PVEntryHandler;
static id PVEntryGesture;
static CGPoint PVEntryStartPoint;
static CGSize PVEntryWindowSize;
static NSTimeInterval PVEntryBeganAt;
static NSTimeInterval PVEntryEndedAt;
static CGPoint PVEntryEndPoint;
static NSString *PVEntryForegroundBundle;
static NSTimeInterval PVEntryCooldownUntil;
static BOOL PVEntryTransactionHookReady;
static BOOL PVEntryTransitionCompleted;
static __strong id PVEntryCompletedTransaction;
static NSUInteger PVEntryArms;
static NSUInteger PVEntryCommits;
static NSUInteger PVEntryCancels;

static const CGFloat PVEntryCommitRatio = 0.50;
static const NSTimeInterval PVEntryCommitWindow = 1.5;
static const NSTimeInterval PVEntrySettleDelay = 0.05;

static void (*PVEntryOrigBegan)(id, SEL, id);
static void (*PVEntryOrigChanged)(id, SEL, id);
static void (*PVEntryOrigEnded)(id, SEL, id);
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
  PVLog([NSString stringWithFormat:@"r606-entry-abi-unavailable cls=%@ sel=%@", NSStringFromClass(cls), selectorName]);
  return NO;
 }
 MSHookMessageEx(cls, NSSelectorFromString(selectorName), replacement, original);
 return YES;
}

static void PVEntryProbeCompletionSelectors(void) {
 NSArray *probes = @[
  @[ @"SBFluidSwitcherGestureWorkspaceTransaction", @"handleTransitionRequestForGestureComplete:fromGestureManager:", @"v@:@@" ],
  @[ @"SBFluidSwitcherGestureManager", @"completeGestureWithTransitionRequest:", @"v@:@" ]
 ];
 for (NSArray *probe in probes) {
  NSString *className = probe[0];
  NSString *selectorName = probe[1];
  const char *wanted = [probe[2] UTF8String];
  Class cls = NSClassFromString(className);
  SEL selector = NSSelectorFromString(selectorName);
  Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
  const char *actual = method ? method_getTypeEncoding(method) : NULL;
  BOOL match = PVEntryMethodMatches(cls, selectorName, wanted);
  PVLog([NSString stringWithFormat:@"r619-request-probe class=%@ class-present=%d selector=%@ method-present=%d actual=%s wanted=%@ return-argc-match=%d",
         className, cls != Nil, selectorName, method != NULL, actual ? actual : "<none>", probe[2], match]);
 }
}

#pragma mark - 前台应用（只读）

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
  PVLog([@"r606-entry-layout-exception:" stringByAppendingString:exception.name]);
 }
 return nil;
}

static NSString *PVEntryForegroundBundleNow(id manager) {
 @try {
  id transaction = PVEntrySend(manager, @"activeGestureTransaction");
  NSString *bundle = transaction ? PVEntryBundleFromLayout(PVEntrySend(transaction, @"selectedAppLayout")) : nil;
  if (bundle.length) return bundle;
 } @catch (NSException *exception) { }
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
  PVLog([@"r606-entry-scene-exception:" stringByAppendingString:exception.name]);
 }
 return nil;
}

#pragma mark - 状态

static void PVEntryReset(NSString *reason) {
 if (PVEntryState != PVNativeEntryStateIdle)
  PVLog([NSString stringWithFormat:@"r606-entry-reset state=%ld reason=%@", (long)PVEntryState, reason]);
 PVEntryState = PVNativeEntryStateIdle;
 PVEntryGesture = nil;
 PVEntryForegroundBundle = nil;
 PVEntryStartPoint = CGPointZero;
 PVEntryEndPoint = CGPointZero;
 PVEntryWindowSize = CGSizeZero;
 PVEntryBeganAt = 0;
 PVEntryEndedAt = 0;
 PVEntryTransitionCompleted = NO;
 PVEntryCompletedTransaction = nil;
}

static BOOL PVEntrySwipeLooksLikeEntry(void) {
 if (PVEntryWindowSize.height <= 1) return NO;
 CGFloat upward = PVEntryStartPoint.y - PVEntryEndPoint.y;
 if (upward <= PVEntryWindowSize.height * PVEntryCommitRatio) return NO;
 NSTimeInterval ended = PVEntryEndedAt > 0 ? PVEntryEndedAt : NSProcessInfo.processInfo.systemUptime;
 NSTimeInterval elapsed = ended - PVEntryBeganAt;
 return elapsed > 0 && elapsed <= PVEntryCommitWindow;
}

static void PVEntryDescribeCompletedTransaction(id transaction) {
 @try {
  if(!transaction){PVLog(@"r618-transaction-captured nil");return;}
  BOOL hasLayout=[transaction respondsToSelector:NSSelectorFromString(@"selectedAppLayout")];
  BOOL hasSwitcher=[transaction respondsToSelector:NSSelectorFromString(@"switcherViewController")];
  BOOL hasGestureID=[transaction respondsToSelector:NSSelectorFromString(@"gestureID")];
  id layout=hasLayout?PVEntrySend(transaction,@"selectedAppLayout"):nil;
  id switcher=hasSwitcher?PVEntrySend(transaction,@"switcherViewController"):nil;
  id gestureID=hasGestureID?PVEntrySend(transaction,@"gestureID"):nil;
  NSString *bundle=PVEntryBundleFromLayout(layout);
  PVLog([NSString stringWithFormat:@"r618-transaction-captured class=%@ layout=%@ switcher=%@ gestureID=%@ hasLayout=%d hasSwitcher=%d hasGestureID=%d bundle=%@",
         NSStringFromClass([transaction class]),NSStringFromClass([layout class]),NSStringFromClass([switcher class]),
         NSStringFromClass([gestureID class]),hasLayout,hasSwitcher,hasGestureID,bundle?:@"?"]);
 } @catch(NSException *exception) {
  PVLog([@"r618-transaction-introspection-exception:" stringByAppendingString:exception.name]);
 }
}

static void PVEntryCommitAfterTransition(NSString *reason) {
 PVLog([NSString stringWithFormat:@"r618-commit-enter state=%ld transition=%d ended=%d transaction=%@",
        (long)PVEntryState,PVEntryTransitionCompleted,PVEntryEndedAt>0,NSStringFromClass([PVEntryCompletedTransaction class])]);
 if (PVEntryState != PVNativeEntryStateTracking) return;
 if (PVSplitPresentationIsActive()) { PVLog(@"r618-commit-abort pair-active");PVEntryReset(@"pair-active"); return; }
 NSString *bundle = PVEntryForegroundBundle;
 if (!bundle.length) bundle = PVEntryForegroundBundleNow(nil);
 if (!bundle.length) { PVLog(@"r618-commit-abort no-bundle");PVEntryCancels++; PVEntryReset(@"no-bundle"); return; }
 PVNativeEntryHandler handler = PVEntryHandler;
 PVLog([NSString stringWithFormat:@"r618-before-handler bundle=%@ handler=%d",bundle,handler!=nil]);
 BOOL accepted=NO;
 @try { if(handler) accepted=handler(bundle,reason); }
 @catch(NSException *exception) {
  PVLog([NSString stringWithFormat:@"r618-handler-exception name=%@ reason=%@",exception.name,exception.reason?:@"<none>"]);
 }
 PVLog([NSString stringWithFormat:@"r606-entry-commit bundle=%@ accepted=%d reason=%@", bundle, accepted, reason]);
 if (accepted) PVEntryCommits++; else PVEntryCancels++;
 PVEntryCooldownUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
 PVEntryReset(@"committed");
}

static void PVEntryScheduleCommit(NSString *reason) {
 if (PVEntryState != PVNativeEntryStateTracking) return;
 // 系统转场完成可能早于 pan ended；没拿到最终触点时不能用起点判定并 reset。
 if (PVEntryEndedAt <= 0) {
  PVLog([NSString stringWithFormat:@"r617-transition-awaiting-gesture-ended reason=%@",reason]);
  return;
 }
 if (!PVEntrySwipeLooksLikeEntry()) {
  PVLog([NSString stringWithFormat:@"r617-entry-rejected start=%@ end=%@ elapsed=%.3f",
         NSStringFromCGPoint(PVEntryStartPoint),NSStringFromCGPoint(PVEntryEndPoint),PVEntryEndedAt-PVEntryBeganAt]);
  PVEntryCancels++;
  PVEntryReset(@"not-a-swipe");
  return;
 }
 NSString *why = [reason copy];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(PVEntrySettleDelay * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{ PVEntryCommitAfterTransition(why); });
}

#pragma mark - 只读观察点

static void PVEntryHookBegan(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigBegan) PVEntryOrigBegan(self, _cmd, gesture);
 @try {
 if (!PVEntryEnabled || PVEntryState != PVNativeEntryStateIdle || !PVEntryHandler) return;
 if (PVSystemDeviceLocked() || PVSystemSplitInterruptionActive()) return;
 if (PVSplitPresentationIsActive()) return;
 if (NSProcessInfo.processInfo.systemUptime < PVEntryCooldownUntil) return;
 if (![gesture isKindOfClass:UIGestureRecognizer.class]) {
  PVLog(@"r608-entry-gesture-not-a-recognizer");
  return;
 }
 UIView *view = nil;
 @try { view = [(UIGestureRecognizer *)gesture view]; } @catch (NSException *exception) { view = nil; }
 if (!view) return;
 PVEntryGesture = gesture;
 PVEntryStartPoint = [(UIGestureRecognizer *)gesture locationInView:view];
 PVEntryEndPoint = PVEntryStartPoint;
 PVEntryWindowSize = view.bounds.size;
 PVEntryBeganAt = NSProcessInfo.processInfo.systemUptime;
 PVEntryEndedAt = 0;
 PVEntryTransitionCompleted = NO;
 PVEntryForegroundBundle = nil;
 PVEntryState = PVNativeEntryStateTracking;
 PVEntryArms++;
 PVLog([NSString stringWithFormat:@"r606-entry-tracking start=%@ size=%@ bundle=%@",
        NSStringFromCGPoint(PVEntryStartPoint), NSStringFromCGSize(PVEntryWindowSize), PVEntryForegroundBundle ?: @"?"]);
 } @catch (NSException *exception) {
  PVLog([@"r608-entry-began-exception:" stringByAppendingString:exception.name]);
  PVEntryReset(@"began-exception");
 }
}

static void PVEntryHookChanged(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigChanged) PVEntryOrigChanged(self, _cmd, gesture);
 if (PVEntryState != PVNativeEntryStateTracking) return;
 if (![gesture isKindOfClass:UIGestureRecognizer.class]) return;
 @try {
 UIView *view = nil;
 @try { view = [(UIGestureRecognizer *)gesture view]; } @catch (NSException *exception) { view = nil; }
 if (view) PVEntryEndPoint = [(UIGestureRecognizer *)gesture locationInView:view];
 } @catch (NSException *exception) { }
}

static void PVEntryHookEnded(id self, SEL _cmd, id gesture) {
 if (PVEntryOrigEnded) PVEntryOrigEnded(self, _cmd, gesture);
 if (PVEntryState != PVNativeEntryStateTracking) return;
 @try {
 if (![gesture isKindOfClass:UIGestureRecognizer.class]) return;
 UIView *view = nil;
 @try { view = [(UIGestureRecognizer *)gesture view]; } @catch (NSException *exception) { view = nil; }
 if (view) PVEntryEndPoint = [(UIGestureRecognizer *)gesture locationInView:view];
 PVEntryEndedAt = NSProcessInfo.processInfo.systemUptime;
 PVLog([NSString stringWithFormat:@"r617-gesture-ended start=%@ end=%@ elapsed=%.3f",
        NSStringFromCGPoint(PVEntryStartPoint),NSStringFromCGPoint(PVEntryEndPoint),PVEntryEndedAt-PVEntryBeganAt]);
 // 转场和 pan 的回调先后不固定：两者都到齐后才判断；无事务 hook 时以 ended 兜底。
 if (PVEntryTransactionHookReady) {
  if (PVEntryTransitionCompleted) PVEntryScheduleCommit(@"transition-and-gesture-ended");
 } else PVEntryScheduleCommit(@"gesture-ended-fallback");
 } @catch (NSException *exception) {
  PVLog([@"r608-entry-ended-exception:" stringByAppendingString:exception.name]);
  PVEntryReset(@"ended-exception");
 }
}

static void PVEntryHookDidComplete(id self, SEL _cmd) {
 // r616：在原始完成回调可能清空事务之前，从事务自身的 selectedAppLayout 捕获前台 App。
 PVEntryCompletedTransaction = self;
 PVEntryDescribeCompletedTransaction(self);
 @try {
  NSString *bundle=PVEntryBundleFromLayout(PVEntrySend(self,@"selectedAppLayout"));
  if(bundle.length){PVEntryForegroundBundle=[bundle copy];PVLog([@"r616-entry-transaction-bundle:" stringByAppendingString:bundle]);}
  else PVLog(@"r616-entry-transaction-bundle-missing");
 } @catch(NSException *exception) { PVLog([@"r616-entry-transaction-bundle-exception:" stringByAppendingString:exception.name]); }
 if (PVEntryOrigDidComplete) PVEntryOrigDidComplete(self, _cmd);
 if (PVEntryState != PVNativeEntryStateTracking) return;
 PVEntryTransitionCompleted = YES;
 PVLog([NSString stringWithFormat:@"r617-transition-complete ended=%d",PVEntryEndedAt>0]);
 if (PVEntryEndedAt > 0) PVEntryScheduleCommit(@"transition-and-gesture-ended");
}

#pragma mark - 对外

BOOL PVNativeGestureEntryInstall(void) {
 if (PVEntryInstalled) return YES;
 if ([NSFileManager.defaultManager fileExistsAtPath:@"/var/mobile/Library/PVRebuild/disable-entry"]) {
  PVLog(@"r606-entry-disabled-by-panic-file");
  return NO;
 }

 PVEntryProbeCompletionSelectors();
 NSUInteger installed = 0;
 Class managerClass = NSClassFromString(@"SBFluidSwitcherGestureManager");
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureBegan:", "v@:@", (IMP)PVEntryHookBegan, (IMP *)&PVEntryOrigBegan)) installed++;
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureChanged:", "v@:@", (IMP)PVEntryHookChanged, (IMP *)&PVEntryOrigChanged)) installed++;
 if (PVEntryInstallMethod(managerClass, @"_handleSwitcherPanGestureEnded:", "v@:@", (IMP)PVEntryHookEnded, (IMP *)&PVEntryOrigEnded)) installed++;

 Class transactionClass = NSClassFromString(@"SBFluidSwitcherGestureWorkspaceTransaction");
 if (PVEntryInstallMethod(transactionClass, @"_didComplete", "v@:", (IMP)PVEntryHookDidComplete, (IMP *)&PVEntryOrigDidComplete)) {
  PVEntryTransactionHookReady = YES;
  installed++;
 }
 if (!PVEntryTransactionHookReady) PVLog(@"r606-entry-transaction-hook-missing-fallback");

 PVEntryInstalled = installed > 0;
 PVLog([NSString stringWithFormat:@"r606-entry-installed count=%lu transaction=%d", (unsigned long)installed, PVEntryTransactionHookReady]);
 return PVEntryInstalled;
}

void PVNativeGestureEntrySetHandler(PVNativeEntryHandler handler) {
 PVEntryHandler = [handler copy];
 PVLog([NSString stringWithFormat:@"r606-entry-handler-set present=%d", handler != nil]);
}

void PVNativeGestureEntrySetEnabled(BOOL enabled) {
 PVEntryEnabled = enabled;
 if (!enabled) PVEntryReset(@"disabled");
 PVLog([NSString stringWithFormat:@"r606-entry-enabled=%d", enabled]);
}

BOOL PVNativeGestureEntryIsEnabled(void) { return PVEntryEnabled; }

NSString *PVNativeGestureEntryStatus(void) {
 return [NSString stringWithFormat:@"enabled=%d state=%ld arms=%lu commits=%lu cancels=%lu transaction=%d",
          PVEntryEnabled, (long)PVEntryState, (unsigned long)PVEntryArms, (unsigned long)PVEntryCommits,
          (unsigned long)PVEntryCancels, PVEntryTransactionHookReady];
}
