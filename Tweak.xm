#import "PVSplitController.h"
#import "PVNativeEntry.h"
#import "PVKeyboardPlacement.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <errno.h>
#include <limits.h>
#include <math.h>
#include <ptrauth.h>
#include <stdio.h>
#include <stdlib.h>
#include <spawn.h>
#include <string.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <time.h>
#include <unistd.h>

void PVKeyboardDiagTrace(BOOL fullScreen, NSInteger pane, NSInteger focused, CGRect keyboardFrame, CGRect frameA, CGRect frameB) {
 static NSTimeInterval last = 0;
 NSTimeInterval now = NSDate.date.timeIntervalSince1970;
 if (now - last < 1.5) return;
 last = now;
 PVLog([NSString stringWithFormat:@"r512-trace fullscreen=%d pane=%ld focus=%ld kbd=%@ A=%@ B=%@", fullScreen, (long)pane, (long)focused,
        NSStringFromCGRect(keyboardFrame), NSStringFromCGRect(frameA), NSStringFromCGRect(frameB)]);
}
void PVLog(NSString *stage) {
 if(!stage.length)return;
 static dispatch_queue_t queue;static dispatch_semaphore_t slots;static dispatch_once_t queueOnce;
 dispatch_once(&queueOnce,^{
  queue=dispatch_queue_create("com.82flex.pvprototype.log.r524",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
  slots=dispatch_semaphore_create(64);
 });
 // R5.24: never wait for disk or allow a diagnostics burst to grow an unbounded queue.
 if(dispatch_semaphore_wait(slots,DISPATCH_TIME_NOW)!=0)return;
 NSString *entry=[stage copy];long long timestamp=(long long)time(NULL);
 dispatch_async(queue,^{
  @autoreleasepool {
   static NSMutableDictionary<NSString *,NSNumber *> *stamps;
   if(!stamps)stamps=[NSMutableDictionary new];
   BOOL hot=[entry hasPrefix:@"r512-"]||[entry hasPrefix:@"r513-geometry"]||[entry hasPrefix:@"r54-keyboard-target:"]||[entry hasPrefix:@"r52-keyboard-host:"]||[entry hasPrefix:@"r52-keyboard-event"];
   if(hot){
    NSRange space=[entry rangeOfString:@" "];NSString *key=space.location==NSNotFound?entry:[entry substringToIndex:space.location];
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(stamps[key]&&now-[stamps[key] doubleValue]<0.5){dispatch_semaphore_signal(slots);return;}
    stamps[key]=@(now);
   }
   static NSArray<NSString *> *paths;static dispatch_once_t pathsOnce;
   dispatch_once(&pathsOnce,^{
    // R5.23: the collection path must not depend on dladdr path spelling.
    NSMutableArray<NSString *> *candidates=[NSMutableArray arrayWithArray:@[@"/var/mobile/Library/PVRebuild/stages.log",@"/var/mobile/Containers/Data/Application/4B20BD0D-C60D-4A4F-A758-6F58A5900E16/Documents/PVPairPrototype-stages.log"]];Dl_info info={0};
    void *address=ptrauth_strip((void *)&PVLog,ptrauth_key_function_pointer);
    if(dladdr(address,&info)&&info.dli_fname){
     const char *base=strstr(info.dli_fname,"/Library/MobileSubstrate/DynamicLibraries/");
     if(base){NSString *prefix=[[NSString alloc] initWithBytes:info.dli_fname length:(NSUInteger)(base-info.dli_fname) encoding:NSUTF8StringEncoding];
      if(prefix){
       [candidates addObject:@"/var/mobile/Containers/Data/Application/4B20BD0D-C60D-4A4F-A758-6F58A5900E16/Documents/PVPairPrototype/stages.log"];
       [candidates addObject:[prefix stringByAppendingString:@"/mobile/Library/PVRebuild/stages.log"]];
       [candidates addObject:[prefix stringByAppendingString:@"/Library/PVPairPrototype/stages.log"]];
       [candidates addObject:[prefix stringByAppendingString:@"/var/mobile/Library/PVPairPrototype/stages.log"]];
      }}
    }
    NSString *fallback=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/PVPairPrototype/stages.log"];
    if(![candidates containsObject:fallback])[candidates addObject:fallback];
    paths=candidates.copy;
    for(NSString *path in paths)[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
   });
   // Only this serial worker touches the descriptor; ordinary entries reuse it.
   static int fd=-1;static NSTimeInterval retryAfter;
   NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
   if(fd<0&&now>=retryAfter){
    for(NSString *path in paths){fd=open(path.fileSystemRepresentation,O_WRONLY|O_APPEND|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0644);if(fd>=0)break;}
    if(fd<0){retryAfter=now+5.0;NSLog(@"[PV R5.24] log-open-failed errno=%d",errno);}
   }
   if(fd>=0&&dprintf(fd,"%lld pid=%d R524-DIAG %s\n",timestamp,getpid(),entry.UTF8String)<0){close(fd);fd=-1;retryAfter=now+5.0;}
  }
  dispatch_semaphore_signal(slots);
 });
}

static BOOL PVSplitPresentationActive;
// R5.57: native UIKit rotation is confined to this dedicated window. The
// SpringBoard scene rejects geometry requests and is deliberately never changed.
@interface UIWindow (PVR557NativeOrientation)
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation duration:(double)duration;
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation duration:(double)duration force:(BOOL)force;
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation updateStatusBar:(BOOL)updateStatusBar duration:(double)duration force:(BOOL)force;
@end
static const char *PVOrientationType(const char *type) {
 while(type&&*type&&strchr("rnNoORV",*type))type++;
 return type;
}
static BOOL PVNativeWindowOrientationABI(SEL selector,char result,const char *arguments) {
 // Inspect UIKit's actual superclass implementation, never our own override.
 Method method=class_getInstanceMethod(UIWindow.class,selector);
 if(!method)return NO;
 NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
 const char *actual=PVOrientationType(signature.methodReturnType);
 if(!actual||(*actual!=result&&!(result=='B'&&*actual=='c'))||signature.numberOfArguments!=strlen(arguments)+2)return NO;
 for(NSUInteger i=0;i<strlen(arguments);i++){
  const char *type=PVOrientationType([signature getArgumentTypeAtIndex:i+2]);
  if(!type||(*type!=arguments[i]&&!(arguments[i]=='B'&&*type=='c')))return NO;
 }
 return YES;
}
@interface PVPairDemoWindow : UIWindow <PVWindowOrientationHost>
@property(nonatomic) BOOL allowsKeyFocus;
@property(nonatomic) BOOL pvOrientationOverrideActive;
@property(nonatomic) BOOL pvApplyingOrientation;
@property(nonatomic) BOOL pvOrientationRestorePending;
@property(nonatomic) BOOL pvOrientationRestoreScheduled;
@property(nonatomic) NSUInteger pvOrientationRestoreSerial;
@property(nonatomic) NSUInteger pvOrientationRestoreAttempts;
@property(nonatomic) UIInterfaceOrientation pvNativeOrientationTarget;
@property(nonatomic) UIInterfaceOrientation pvNativeOrientationBeforeOverride;
- (UIInterfaceOrientation)pv_diagnosticInterfaceOrientation;
- (UIInterfaceOrientation)pv_pinnedOrientationForIncoming:(UIInterfaceOrientation)orientation;
- (void)pv_cancelPendingOrientationRestore;
- (void)pv_scheduleOrientationRestoreCheck;
- (void)pv_wakePendingOrientationRestore;
@end
@implementation PVPairDemoWindow
- (BOOL)canBecomeKeyWindow {return self.allowsKeyFocus;}
- (UIInterfaceOrientation)pv_effectiveInterfaceOrientation {
 SEL getter=NSSelectorFromString(@"_windowInterfaceOrientation");
 if(!PVNativeWindowOrientationABI(getter,'q',""))return UIInterfaceOrientationUnknown;
 IMP implementation=method_getImplementation(class_getInstanceMethod(UIWindow.class,getter));
 UIInterfaceOrientation value=((UIInterfaceOrientation(*)(id,SEL))implementation)(self,getter);
 // Interface-orientation values are not ordered by their declaration names.
 return (UIInterfaceOrientationIsPortrait(value)||UIInterfaceOrientationIsLandscape(value))?value:UIInterfaceOrientationUnknown;
}
- (BOOL)pv_hasOrientationOverride {return self.pvOrientationOverrideActive;}
- (UIInterfaceOrientation)pv_diagnosticInterfaceOrientation {
 SEL getter=NSSelectorFromString(@"interfaceOrientation");
 if(!PVNativeWindowOrientationABI(getter,'q',""))return UIInterfaceOrientationUnknown;
 IMP implementation=method_getImplementation(class_getInstanceMethod(UIWindow.class,getter));
 return ((UIInterfaceOrientation(*)(id,SEL))implementation)(self,getter);
}
- (UIInterfaceOrientation)pv_pinnedOrientationForIncoming:(UIInterfaceOrientation)orientation {
 if(self.pvOrientationOverrideActive&&!self.pvApplyingOrientation&&PVSplitPresentationActive&&!self.hidden&&!PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive())return self.pvNativeOrientationTarget;
 return orientation;
}
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation duration:(double)duration {
 if(!PVNativeWindowOrientationABI(_cmd,'v',"qd"))return;
 UIInterfaceOrientation wanted=[self pv_pinnedOrientationForIncoming:orientation];
 if(wanted!=orientation)PVLog([NSString stringWithFormat:@"r557-window-native-pinned entry=2 incoming=%ld target=%ld",(long)orientation,(long)wanted]);
 [super _setRotatableViewOrientation:wanted duration:duration];
}
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation duration:(double)duration force:(BOOL)force {
 if(!PVNativeWindowOrientationABI(_cmd,'v',"qdB"))return;
 UIInterfaceOrientation wanted=[self pv_pinnedOrientationForIncoming:orientation];
 if(wanted!=orientation)PVLog([NSString stringWithFormat:@"r557-window-native-pinned entry=3 incoming=%ld target=%ld",(long)orientation,(long)wanted]);
 [super _setRotatableViewOrientation:wanted duration:duration force:force];
}
- (void)_setRotatableViewOrientation:(UIInterfaceOrientation)orientation updateStatusBar:(BOOL)updateStatusBar duration:(double)duration force:(BOOL)force {
 if(!PVNativeWindowOrientationABI(_cmd,'v',"qBdB"))return;
 UIInterfaceOrientation wanted=[self pv_pinnedOrientationForIncoming:orientation];
 if(wanted!=orientation)PVLog([NSString stringWithFormat:@"r557-window-native-pinned entry=4 incoming=%ld target=%ld",(long)orientation,(long)wanted]);
 // This overlay must not rotate the shared SpringBoard status bar.
 [super _setRotatableViewOrientation:wanted updateStatusBar:(self.pvOrientationOverrideActive?NO:updateStatusBar) duration:duration force:force];
}
- (BOOL)pv_requestInterfaceOrientation:(UIInterfaceOrientation)orientation {
 NSAssert(NSThread.isMainThread,@"Window orientation is main-thread only");
 if(self.pvApplyingOrientation||self.hidden||!self.rootViewController||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return NO;
 if(!UIInterfaceOrientationIsPortrait(orientation)&&!UIInterfaceOrientationIsLandscape(orientation))return NO;
 SEL rotate=NSSelectorFromString(@"_setRotatableViewOrientation:updateStatusBar:duration:force:");
 if(!PVNativeWindowOrientationABI(rotate,'v',"qBdB")){
  PVLog(@"r557-window-native-api-abi-unavailable-no-scene-fallback");return NO;
 }
 UIInterfaceOrientation current=[self pv_effectiveInterfaceOrientation];
 if(current==UIInterfaceOrientationUnknown){PVLog(@"r557-window-native-readback-unavailable");return NO;}
 [self pv_cancelPendingOrientationRestore];
 if(!self.pvOrientationOverrideActive)self.pvNativeOrientationBeforeOverride=current;
 self.pvNativeOrientationTarget=orientation;self.pvOrientationOverrideActive=YES;
 self.pvApplyingOrientation=YES;
 BOOL submitted=NO;
 @try {
  [self _setRotatableViewOrientation:orientation updateStatusBar:NO duration:0.20 force:YES];
  [self.rootViewController.view setNeedsLayout];submitted=YES;
  PVLog([NSString stringWithFormat:@"r557-window-native-request target=%ld native=%ld secondary=%ld window=%@ root=%@ scene=%ld pixel-ready-unverified",(long)orientation,(long)[self pv_effectiveInterfaceOrientation],(long)[self pv_diagnosticInterfaceOrientation],NSStringFromCGRect(self.bounds),NSStringFromCGRect(self.rootViewController.view.bounds),(long)self.windowScene.interfaceOrientation]);
 }@catch(NSException *exception){PVLog([@"r557-window-native-exception:" stringByAppendingString:exception.name]);}
 @finally {self.pvApplyingOrientation=NO;}
 return submitted; // Submission is NOT native readback or a remote-frame fence.
}
- (void)pv_cancelPendingOrientationRestore {
 self.pvOrientationRestoreSerial++;self.pvOrientationRestoreAttempts=0;
 self.pvOrientationRestorePending=NO;self.pvOrientationRestoreScheduled=NO;
}
- (void)pv_scheduleOrientationRestoreCheck {
 if(!self.pvOrientationRestorePending||self.pvOrientationRestoreScheduled||self.pvOrientationRestoreAttempts>=8)return;
 self.pvOrientationRestoreScheduled=YES;
 NSUInteger serial=self.pvOrientationRestoreSerial;__weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.50*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) window=weakSelf;
  if(!window||window.pvOrientationRestoreSerial!=serial||!window.pvOrientationRestorePending)return;
  window.pvOrientationRestoreScheduled=NO;
  // New pairs/resumes cancel this ticket in PVSetSplitPresentationActive.
  if(PVSplitPresentationActive)return;
  [window pv_restoreInterfaceOrientation];
 });
}
- (void)pv_wakePendingOrientationRestore {
 if(PVSplitPresentationActive||!self.pvOrientationRestorePending)return;
 self.pvOrientationRestoreSerial++;self.pvOrientationRestoreAttempts=0;self.pvOrientationRestoreScheduled=NO;
 [self pv_restoreInterfaceOrientation];
}
- (void)pv_restoreInterfaceOrientation {
 NSAssert(NSThread.isMainThread,@"Window orientation restore is main-thread only");
 if(!self.pvOrientationOverrideActive||self.pvApplyingOrientation)return;
 if(!self.pvOrientationRestorePending){self.pvOrientationRestorePending=YES;self.pvOrientationRestoreSerial++;self.pvOrientationRestoreAttempts=0;}
 if(self.pvOrientationRestoreAttempts>=8)return;
 self.pvOrientationRestoreAttempts++;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){[self pv_scheduleOrientationRestoreCheck];return;}
 UIInterfaceOrientation previous=self.pvNativeOrientationBeforeOverride;
 self.pvApplyingOrientation=YES;
 @try {
  [self _setRotatableViewOrientation:previous updateStatusBar:NO duration:0 force:YES];
  UIInterfaceOrientation actual=[self pv_effectiveInterfaceOrientation];
  CGRect root=self.rootViewController.view.bounds;
  BOOL landscape=UIInterfaceOrientationIsLandscape(previous);
  BOOL geometryReady=CGRectGetWidth(self.bounds)>1&&CGRectGetHeight(self.bounds)>1&&CGRectGetWidth(root)>1&&CGRectGetHeight(root)>1&&(CGRectGetWidth(self.bounds)>CGRectGetHeight(self.bounds))==landscape&&(CGRectGetWidth(root)>CGRectGetHeight(root))==landscape;
  BOOL restored=actual==previous&&geometryReady;
  if(restored){self.pvOrientationOverrideActive=NO;self.pvNativeOrientationTarget=UIInterfaceOrientationUnknown;self.pvNativeOrientationBeforeOverride=UIInterfaceOrientationUnknown;[self pv_cancelPendingOrientationRestore];}
  PVLog([NSString stringWithFormat:@"r557-window-native-restore previous=%ld native=%ld confirmed=%d scene=%ld",(long)previous,(long)actual,restored,(long)self.windowScene.interfaceOrientation]);
 }@catch(NSException *exception){PVLog([@"r557-window-native-restore-exception:" stringByAppendingString:exception.name]);}
 @finally {self.pvApplyingOrientation=NO;}
 if(self.pvOrientationOverrideActive){
  if(self.pvOrientationRestoreAttempts>=8)PVLog(@"r557-window-native-restore-pending-awaiting-safe-wake");
  else [self pv_scheduleOrientationRestoreCheck];
 }
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
 // R5.29: yield native gesture starts BEFORE asking remote app hosts to hit-test.
 // No recognizer, event forwarding, synthetic input or viewport resize is used.
 if(PVSplitPresentationActive&&CGRectContainsPoint(self.bounds,point)){
  UIEdgeInsets safe=self.safeAreaInsets;
  CGFloat top=MIN(MAX(safe.top,12.0),CGRectGetHeight(self.bounds)*0.15);
  CGFloat bottom=MIN(MAX(safe.bottom,12.0),CGRectGetHeight(self.bounds)*0.15);
  if(point.y<CGRectGetMinY(self.bounds)+top||point.y>=CGRectGetMaxY(self.bounds)-bottom)return nil;
 }
 UIView *hit=[super hitTest:point withEvent:event];
 return (hit==self||hit==self.rootViewController.view)?nil:hit;
}
@end
static PVPairDemoWindow *PVWindow;
static __weak UIWindow *PVPreviousKeyWindow;
void PVSetSplitPresentationActive(BOOL active) {
 NSCAssert(NSThread.isMainThread,@"PV layering is main-thread only");
 PVSplitPresentationActive=active;
 if(active)[PVWindow pv_cancelPendingOrientationRestore];
 // The app-hosting window is not an alert and must not cover system input.
 if(PVWindow)PVWindow.windowLevel=active?UIWindowLevelNormal+1:UIWindowLevelAlert+1;
 PVLog([NSString stringWithFormat:@"r52-split-layer active=%d level=%.0f",active,(double)PVWindow.windowLevel]);
}
void PVSetSplitKeyboardVisible(BOOL visible) {
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{PVSetSplitKeyboardVisible(visible);});return;}
 if(!PVWindow||!PVSplitPresentationActive)return;
 UIWindowLevel wanted=visible?UIWindowLevelNormal:(UIWindowLevelNormal+1);
 if(fabs(PVWindow.windowLevel-wanted)<0.1)return;
 PVWindow.windowLevel=wanted;
 PVLog([NSString stringWithFormat:@"r521-window-level keyboard=%d level=%.0f",visible,(double)wanted]);
}
// R5.25 cleanup: the duplicate definition above caused a redeclaration error; keep one.
static BOOL PVRuntimeFlag(id target,NSString *selectorName) {
 SEL selector=NSSelectorFromString(selectorName);
 return target&&[target respondsToSelector:selector]&&((BOOL(*)(id,SEL))objc_msgSend)(target,selector);
}
static id PVSharedSystemController(NSString *className) {
 Class cls=NSClassFromString(className);SEL shared=NSSelectorFromString(@"sharedInstance");
 return cls&&[cls respondsToSelector:shared]?((id(*)(id,SEL))objc_msgSend)(cls,shared):nil;
}
BOOL PVSystemDeviceLocked(void) {return !UIApplication.sharedApplication.protectedDataAvailable;}
BOOL PVSystemSplitInterruptionActive(void) {
 @try {
  id control=PVSharedSystemController(@"SBControlCenterController");
  for(NSString *key in @[@"isPresentedOrDismissing",@"isPresented",@"isVisible"])
   if(PVRuntimeFlag(control,key))return YES;
  id notification=PVSharedSystemController(@"SBNotificationCenterController");
  if(PVRuntimeFlag(notification,@"isVisible"))return YES;
  id cover=PVSharedSystemController(@"SBCoverSheetPresentationManager");
  for(NSString *key in @[@"isTransitioning",@"isPresented",@"isVisibleAndNotDisappearing"])
   if(PVRuntimeFlag(cover,key))return YES;
 }@catch(NSException *e){PVLog([@"r525-system-panel-query-exception:" stringByAppendingString:e.name]);}
 return NO;
}
void PVSetOverlayKeyFocus(BOOL focus) {
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{PVSetOverlayKeyFocus(focus);});return;}
 if(!PVWindow)return;
 if(focus){
  if(!UIApplication.sharedApplication.protectedDataAvailable)return;
  if(!PVWindow.isKeyWindow){
   for(UIWindow *window in PVWindow.windowScene.windows)if(window.isKeyWindow&&window!=PVWindow){PVPreviousKeyWindow=window;break;}
   PVWindow.allowsKeyFocus=YES;[PVWindow makeKeyWindow];
  }
 }else{
  [PVWindow endEditing:YES];
  if(PVWindow.isKeyWindow){[PVWindow resignKeyWindow];if(PVPreviousKeyWindow&&!PVPreviousKeyWindow.hidden)[PVPreviousKeyWindow makeKeyWindow];}
  PVWindow.allowsKeyFocus=NO;PVPreviousKeyWindow=nil;
 }
}
static BOOL PVScheduled;
static NSUInteger PVAttempts;
static void PVTryUI(void);
static void PVScheduleAttempt(NSTimeInterval delay) {
 if(PVScheduled||PVAttempts>=24)return;
 PVScheduled=YES;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{PVScheduled=NO;PVTryUI();});
}
// R5.30: a normal window level is scene-relative. Never host in an accessory
// scene (the device previously selected SBSystemApertureCurtainWindowScene).
static NSInteger PVMainSceneEvidence(UIWindowScene *scene) {
 if(![scene isKindOfClass:UIWindowScene.class]||scene.screen!=UIScreen.mainScreen)return 0;
 if(scene.activationState!=UISceneActivationStateForegroundActive&&scene.activationState!=UISceneActivationStateForegroundInactive)return 0;
 Class accessory=NSClassFromString(@"SBAccessoryWindowScene"),curtain=NSClassFromString(@"SBSystemApertureCurtainWindowScene");
 if((accessory&&[scene isKindOfClass:accessory])||(curtain&&[scene isKindOfClass:curtain]))return 0;
 // Positive evidence only. Do not infer primary ownership from foreground state.
 Class primary=NSClassFromString(@"SBWindowScene");
 SEL selector=NSSelectorFromString(@"isMainDisplayWindowScene");
 @try {
  BOOL hasHomeWindow=NO;
  Class home=NSClassFromString(@"SBHomeScreenWindow");
  if(home)for(UIWindow *window in scene.windows)
   if(window!=PVWindow&&[window isKindOfClass:home]&&window.windowScene==scene){hasHomeWindow=YES;break;}
  if(primary&&[scene isKindOfClass:primary]&&[scene respondsToSelector:selector]){
   NSMethodSignature *signature=[scene methodSignatureForSelector:selector];
   const char *type=signature.methodReturnType;
   if(signature.numberOfArguments==2&&signature.methodReturnLength==sizeof(BOOL)&&type&&(type[0]=='B'||type[0]=='c')){
    if(!((BOOL(*)(id,SEL))objc_msgSend)(scene,selector))return 0;
    return hasHomeWindow?2:1;
   }
   return 0;
  }
  // Compatibility path: an actual SpringBoard Home window is positive evidence,
  // not a fallback to any visible/key window or a guessed scene role number.
  return hasHomeWindow?2:0;
 }@catch(NSException *exception){return 0;}
}
static UIWindowScene *PVScene(UIApplication *app) {
 NSMutableSet<UIWindowScene *> *scenes=[NSMutableSet new];
 for(UIScene *scene in app.connectedScenes)
  if([scene isKindOfClass:UIWindowScene.class])[scenes addObject:(UIWindowScene *)scene];
 // app.windows is only a source of scene candidates; it grants no eligibility.
 for(UIWindow *window in app.windows)if(window!=PVWindow&&window.windowScene)[scenes addObject:window.windowScene];
 NSMutableSet<UIWindowScene *> *eligible=[NSMutableSet new];NSInteger strongest=0;
 for(UIWindowScene *scene in scenes){
  NSInteger evidence=PVMainSceneEvidence(scene);
  PVLog([NSString stringWithFormat:@"r530-scene-candidate class=%@ state=%ld mainScreen=%d evidence=%ld",NSStringFromClass(scene.class),(long)scene.activationState,scene.screen==UIScreen.mainScreen,(long)evidence]);
  if(!evidence||evidence<strongest)continue;
  if(evidence>strongest){[eligible removeAllObjects];strongest=evidence;}
  [eligible addObject:scene];
 }
 if(PVWindow.windowScene&&[eligible containsObject:PVWindow.windowScene])return PVWindow.windowScene;
 UIWindowScene *active=nil,*inactive=nil;NSUInteger activeCount=0,inactiveCount=0;
 for(UIWindowScene *scene in eligible){
  if(scene.activationState==UISceneActivationStateForegroundActive){active=scene;activeCount++;}
  else {inactive=scene;inactiveCount++;}
 }
 if(activeCount==1)return active;
 if(activeCount==0&&inactiveCount==1)return inactive;
 if(activeCount>1||inactiveCount>1)PVLog(@"r530-primary-scene-ambiguous-no-arbitrary-choice");
 return nil;
}
static void PVTryUI(void) {
 NSCAssert(NSThread.isMainThread,@"PV UI must run on main thread");
 PVAttempts++;
 UIApplication *app=UIApplication.sharedApplication;
 if(!app){PVLog(@"wait-application");PVScheduleAttempt(1);return;}
 if(!app.protectedDataAvailable){PVWindow.hidden=YES;PVLog(@"wait-unlock");return;}
 UIWindowScene *scene=PVScene(app);
 PVLog([NSString stringWithFormat:@"attempt=%lu scenes=%lu selectedScene=%@",(unsigned long)PVAttempts,(unsigned long)app.connectedScenes.count,scene?NSStringFromClass(scene.class):@"none"]);
 if(!scene){
  PVLog(@"r530-primary-scene-not-ready-no-accessory-or-legacy-fallback");
  BOOL slowRetry=PVAttempts>=24;if(slowRetry)PVAttempts=23;
  PVScheduleAttempt(slowRetry?5.0:1.0);return;
 }
 if(!PVWindow){
  PVWindow=[[PVPairDemoWindow alloc] initWithWindowScene:scene];
  PVWindow.backgroundColor=UIColor.clearColor;
  PVWindow.windowLevel=PVSplitPresentationActive?UIWindowLevelNormal+1:UIWindowLevelAlert+1;
  PVWindow.rootViewController=[PVSplitController new];
  PVLog(@"window-created-scene");
  PVLog([NSString stringWithFormat:@"r530-primary-scene-attached class=%@ evidence=%ld",NSStringFromClass(scene.class),(long)PVMainSceneEvidence(scene)]);
 }else if(PVWindow.windowScene!=scene){
  [PVWindow pv_restoreInterfaceOrientation];
  if([PVWindow pv_hasOrientationOverride]){PVLog(@"r557-window-scene-reattach-deferred-until-restored");PVScheduleAttempt(1.0);return;}
  PVWindow.windowScene=scene;PVLog(@"r530-primary-scene-reattached");
 }
 // Bootstrap/wake must not overwrite UIKit's independently rotated window.
 if(![PVWindow pv_hasOrientationOverride])PVWindow.frame=scene.coordinateSpace.bounds;
 PVWindow.hidden=NO;
 [PVWindow.rootViewController loadViewIfNeeded];
 [PVWindow.rootViewController.view setNeedsLayout];
 [PVWindow.rootViewController.view layoutIfNeeded];
 PVLog([NSString stringWithFormat:@"window-ready hidden=%d bounds=%@",PVWindow.hidden,NSStringFromCGRect(PVWindow.bounds)]);
 // v0.1.5: 原版上滑入口：窗口就绪后自动 arm 系统 Home 手势入口，无需悬浮球/按钮
 if(!PVNativeEntryIsArmed()){
  BOOL armed=PVNativeEntryArm();
  PVLog([NSString stringWithFormat:@"v015-auto-arm native-entry=%d",armed?1:0]);
 }
 // R5.34: bootstrap only publishes the floating button. Never auto-open a
 // picker or auto-arm an App A -> Home transition without a user's tap.
}
static void PVRequest(NSString *reason) {
 dispatch_async(dispatch_get_main_queue(),^{PVLog(reason);PVAttempts=0;PVScheduleAttempt(0.7);});
}
@interface PVBootstrapObserver : NSObject
- (void)wake:(NSNotification *)n;
- (void)suspend:(NSNotification *)n;
@end
@implementation PVBootstrapObserver
- (void)wake:(NSNotification *)n {
 dispatch_async(dispatch_get_main_queue(),^{[PVWindow pv_wakePendingOrientationRestore];});
 PVRequest([@"notification:" stringByAppendingString:n.name]);
}
- (void)suspend:(NSNotification *)n {dispatch_async(dispatch_get_main_queue(),^{if([PVWindow.rootViewController respondsToSelector:@selector(stopPair)])[(PVSplitController *)PVWindow.rootViewController stopPair];PVWindow.hidden=YES;PVLog(@"hidden-protected-data-unavailable-hosts-released");});}
@end
static PVBootstrapObserver *PVObserver;

// Scope native in-parent keyboard alignment to registered app presentations.
static void PVNoteSceneHostAlign(UIView *container,UIView *host) {
 static NSTimeInterval last;NSTimeInterval now=NSDate.date.timeIntervalSince1970;
 if(now-last<2.0)return;last=now;
 PVLog([NSString stringWithFormat:@"r521-scene-host-align container=%@ host=%@",NSStringFromClass(container.class),NSStringFromClass(host.class)]);
}
// iOS 上 system() 被标记不可用，改用 posix_spawn 调 killall。
extern char **environ;
static void PVRespringNow(void) {
 pid_t pid = 0;
 char *argv[] = {(char *)"/usr/bin/killall", (char *)"SpringBoard", NULL};
 int rc = posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, argv, environ);
 if (rc != 0) {
  char *argv9[] = {(char *)"/usr/bin/killall", (char *)"-9", (char *)"SpringBoard", NULL};
  posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, argv9, environ);
 }
 PVLog(@"respring-spawned");
}

// v0.1.2: Settings 面板通过 Darwin 通知驱动 SpringBoard 侧动作。
static void PVOpenPanelRequest(void) {
 PVRequest(@"panel-request");
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  if([PVWindow.rootViewController respondsToSelector:@selector(openPanel)]){[(PVSplitController *)PVWindow.rootViewController openPanel];PVLog(@"panel-opened-by-settings");}
  else PVLog(@"panel-open-skipped-window-missing");
 });
}

static void PVDarwinAction(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
 if(!name)return;
 NSString *action=[[(__bridge NSString *)name copy] substringFromIndex:[@"com.minis.pv.rebuild/" length]];
 dispatch_async(dispatch_get_main_queue(),^{
  PVLog([@"darwin-action:" stringByAppendingString:action]);
  if([action isEqualToString:@"openPanel"]){PVOpenPanelRequest();}
  else if([action isEqualToString:@"stopPair"]){if([PVWindow.rootViewController respondsToSelector:@selector(stopPair)])[(PVSplitController *)PVWindow.rootViewController stopPair];}
  else if([action isEqualToString:@"respring"]){PVRespringNow();}
 });
}

static void PVRegisterDarwinActions(void) {
 static dispatch_once_t once;dispatch_once(&once,^{
  CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PVDarwinAction,CFSTR("com.minis.pv.rebuild/openPanel"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
  CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PVDarwinAction,CFSTR("com.minis.pv.rebuild/stopPair"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
  CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PVDarwinAction,CFSTR("com.minis.pv.rebuild/respring"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
  PVLog(@"darwin-actions-registered");
 });
}

%hook _UISceneLayerHostContainerView
- (void)_adjustHostViewFrameAlignment:(UIView *)host {
 PVNoteSceneHostAlign((UIView *)self,host);
 PVKeyboardPlacementWillAlign((UIView *)self,host);
 %orig;
 PVKeyboardPlacementDidAlign((UIView *)self,host);
}
- (void)layoutSubviews {
 PVKeyboardPlacementWillLayout((UIView *)self);
 %orig;
 PVKeyboardPlacementDidLayout((UIView *)self);
}
%end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
 %orig;
 PVRequest(@"springboard-launch-hook");
}
%end

%ctor {
 @autoreleasepool {
  if([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]){
   PVLog(@"v014-constructor-loaded");
   PVRegisterDarwinActions();
   {
    NSUserDefaults *pvprefs=[[NSUserDefaults alloc] initWithSuiteName:@"com.minis.pv.rebuild"];
    if([pvprefs objectForKey:@"enabled"]&&![pvprefs boolForKey:@"enabled"]){PVLog(@"v012-disabled-by-prefs");return;}
   }
   PVLog(@"r529-native-edges-and-scene-state-loaded");
   PVLog(@"r530-primary-window-scene-selection-loaded");
   PVLog(@"r558-scene-presentation-orientation-loaded version=0.1.0-67+roothide1 scene-geometry-disabled");
   PVLog(@"r559-divider-pacing-loaded version=0.1.0-67+roothide1 native-live-host latest-target display-paced final-flush pixel-ready-unverified");
   PVLog(@"r560-interaction-latency-loaded version=0.1.0-67+roothide1 monotonic-divider-cap keyboard-early-fullscreen native-live-host pixel-ready-unverified");
   PVLog(@"r561-audit-fixes-loaded version=0.1.0-67+roothide1 initial-keyboard-catchup stationary-target-skip sampled-layout-diagnostics pixel-ready-unverified input-runtime-unverified");
   %init;
   dispatch_async(dispatch_get_main_queue(),^{
    PVNativeEntryInstallHooks();
    PVLog([NSString stringWithFormat:@"v015-native-entry-hooks-installed=%d", PVNativeEntryHooksReady()?1:0]);
   PVObserver=[PVBootstrapObserver new];
    NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
    for(NSString *name in @[UIApplicationDidFinishLaunchingNotification,UIApplicationDidBecomeActiveNotification,UISceneDidActivateNotification,UIApplicationProtectedDataDidBecomeAvailable])
     [c addObserver:PVObserver selector:@selector(wake:) name:name object:nil];
    [c addObserver:PVObserver selector:@selector(suspend:) name:UIApplicationProtectedDataWillBecomeUnavailable object:nil];
    PVRequest(@"constructor-startup-fallback");
   });
  }
 }
}
