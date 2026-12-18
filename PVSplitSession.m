#import "PVSplitSession.h"
#import "PVKeyboardPlacement.h"
#import "PVSplitController.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>
#import <QuartzCore/QuartzCore.h>

// Runtime-only declarations: never link UIKit private symbols by name.
@protocol PVR5Settings <NSObject,NSCopying,NSMutableCopying>
- (id)copy;
- (id)mutableCopy;
- (CGRect)frame;
- (void)setFrame:(CGRect)value;
- (BOOL)isForeground;
- (void)setForeground:(BOOL)value;
- (NSInteger)interfaceOrientation;
- (void)setInterfaceOrientation:(NSInteger)value;
- (NSUInteger)deactivationReasons;
- (void)setDeactivationReasons:(NSUInteger)value;
@end
// R5.29: a scoped FBScene observer, not a SpringBoard/gesture-manager hook.
@protocol FBSceneObserver <NSObject>
@optional
- (void)scene:(id)scene didApplyUpdateWithContext:(id)context;
- (void)scene:(id)scene didCompleteUpdateWithContext:(id)context error:(NSError *)error;
@end
@protocol PVR5Scene <NSObject>
- (void)addObserver:(id)observer;
- (void)removeObserver:(id)observer;
- (id<PVR5Settings>)settings;
- (id)uiPresentationManager;
- (void)updateSettings:(id)settings withTransitionContext:(id)context completion:(id)completion;
@end
@protocol PVR5ManagerInit <NSObject>
- (instancetype)_initWithScene:(id)scene __attribute__((objc_method_family(init)));
- (instancetype)_initWithScene:(id)scene keyboardProxyLayerManager:(id)manager __attribute__((objc_method_family(init)));
@end
@protocol PVR5Presenter <NSObject>
- (UIView *)newSnapshotPresentationView __attribute__((ns_returns_retained));
- (UIView *)presentationView;
- (void)activate;
- (void)deactivate;
- (void)invalidate;
@end

static id PVObject(id target, NSString *name) {
 SEL selector=NSSelectorFromString(name);
 return target && [target respondsToSelector:selector]?((id(*)(id,SEL))objc_msgSend)(target,selector):nil;
}
static BOOL PVMethods(id target, NSArray<NSString *> *names) {
 for(NSString *name in names)if(![target respondsToSelector:NSSelectorFromString(name)])return NO;
 return target!=nil;
}
static BOOL PVValidRect(CGRect frame) {
 return isfinite(frame.origin.x)&&isfinite(frame.origin.y)&&isfinite(frame.size.width)&&isfinite(frame.size.height)&&frame.size.width>0&&frame.size.height>0;
}
static BOOL PVNearRect(CGRect a,CGRect b) {
 return fabs(a.origin.x-b.origin.x)<1&&fabs(a.origin.y-b.origin.y)<1&&fabs(a.size.width-b.size.width)<1&&fabs(a.size.height-b.size.height)<1;
}
// R5.58: FBScene settings use portrait-reference display points, while the
// native presenter lives in an already-rotated window's logical pane bounds.
// A narrow landscape pane is still landscape; never infer this from aspect.
static CGRect PVSceneReferenceFrame(CGRect logicalBounds,UIInterfaceOrientation orientation) {
 CGSize size=logicalBounds.size;
 if(UIInterfaceOrientationIsLandscape(orientation))size=CGSizeMake(size.height,size.width);
 return (CGRect){CGPointZero,size};
}
static BOOL PVReadPresentationStyle(id context,unsigned long long *value) {
 SEL selector=NSSelectorFromString(@"appearanceStyle");
 if(!context||![context respondsToSelector:selector])return NO;
 NSMethodSignature *sig=[context methodSignatureForSelector:selector];
 if(!sig||sig.numberOfArguments!=2||sig.methodReturnLength!=sizeof(*value)||strcmp(sig.methodReturnType,@encode(unsigned long long))!=0)return NO;
 *value=((unsigned long long(*)(id,SEL))objc_msgSend)(context,selector);return YES;
}
static BOOL PVPresentationStyleSetterABI(id context) {
 SEL selector=NSSelectorFromString(@"setAppearanceStyle:");
 if(!context||![context respondsToSelector:selector])return NO;
 NSMethodSignature *sig=[context methodSignatureForSelector:selector];
 return sig&&sig.numberOfArguments==3&&strcmp(sig.methodReturnType,@encode(void))==0&&strcmp([sig getArgumentTypeAtIndex:2],@encode(unsigned long long))==0;
}
static BOOL PVReadHostTransform(id transformer,CGAffineTransform *value) {
 if(!transformer){*value=CGAffineTransformIdentity;return YES;}
 SEL selector=NSSelectorFromString(@"transform");
 if(![transformer respondsToSelector:selector])return NO;
 NSMethodSignature *sig=[transformer methodSignatureForSelector:selector];
 if(!sig||sig.numberOfArguments!=2||sig.methodReturnLength!=sizeof(*value)||strcmp(sig.methodReturnType,@encode(CGAffineTransform))!=0)return NO;
 *value=((CGAffineTransform(*)(id,SEL))objc_msgSend)(transformer,selector);return YES;
}
static NSString *PVInsetGetter(UIInterfaceOrientation orientation) {
 switch(orientation){
  case UIInterfaceOrientationLandscapeLeft:return @"safeAreaInsetsLandscapeLeft";
  case UIInterfaceOrientationLandscapeRight:return @"safeAreaInsetsLandscapeRight";
  case UIInterfaceOrientationPortraitUpsideDown:return @"safeAreaInsetsPortraitUpsideDown";
  default:return @"safeAreaInsetsPortrait";
 }
}
static SEL PVSetter(NSString *getter) {
 return NSSelectorFromString([NSString stringWithFormat:@"set%@%@:",[[getter substringToIndex:1] uppercaseString],[getter substringFromIndex:1]]);
}
static UIEdgeInsets PVGetInsets(id settings,NSString *getter) {
 return ((UIEdgeInsets(*)(id,SEL))objc_msgSend)(settings,NSSelectorFromString(getter));
}
static void PVSetInsets(id settings,NSString *getter,UIEdgeInsets insets) {
 ((void(*)(id,SEL,UIEdgeInsets))objc_msgSend)(settings,PVSetter(getter),insets);
}

// R5.33: FBScene._transactionID and FBSceneUpdateContext.transactionID are Q.
// Reject changed ABI; do not reinterpret an object or truncate a transaction ID.
static BOOL PVReadTransactionID(id object,NSString *name,unsigned long long *value) {
 SEL selector=NSSelectorFromString(name);
 if(!object||![object respondsToSelector:selector])return NO;
 NSMethodSignature *sig=[object methodSignatureForSelector:selector];
 if(!sig||sig.numberOfArguments!=2||sig.methodReturnLength!=sizeof(*value)||strcmp(sig.methodReturnType,@encode(unsigned long long))!=0)return NO;
 *value=((unsigned long long(*)(id,SEL))objc_msgSend)(object,selector);return YES;
}

// All teardown stages are isolated; a presenter exception cannot skip scene restore.
static void PVReleaseLease(id<PVR5Scene> scene,id<PVR5Settings> original,NSDictionary<NSString *,NSValue *> *insets,id<PVR5Presenter> presenter,UIView *view) {
 PVKeyboardPlacementUnregister(view);
 @try{[view removeFromSuperview];}@catch(NSException *e){PVLog([@"r5-remove:" stringByAppendingString:e.name]);}
 @try{[presenter deactivate];}@catch(NSException *e){PVLog([@"r5-deactivate:" stringByAppendingString:e.name]);}
 @try{[presenter invalidate];}@catch(NSException *e){PVLog([@"r5-invalidate:" stringByAppendingString:e.name]);}
 if(!scene||!original)return;
 @try{
  id<PVR5Settings> current=[scene settings];id<PVR5Settings> restore=[current mutableCopy];
  if(!restore){PVLog(@"r5-restore-no-settings");return;}
  [restore setFrame:[original frame]];[restore setInterfaceOrientation:[original interfaceOrientation]];
  BOOL unlocked=UIApplication.sharedApplication.protectedDataAvailable;
  // Passive teardown may demote our foreground lease, but never promote a scene.
  [restore setForeground:unlocked&&[original isForeground]&&[current isForeground]];
  // Never erase a lock/interruption reason added after our foreground request.
  [restore setDeactivationReasons:[original deactivationReasons]|[current deactivationReasons]];
  for(NSString *getter in insets)if([restore respondsToSelector:PVSetter(getter)])PVSetInsets(restore,getter,[insets[getter] UIEdgeInsetsValue]);
  [scene updateSettings:restore withTransitionContext:nil completion:nil];
  PVLog(@"r5-original-scene-fields-restore-submitted");
 }@catch(NSException *e){PVLog([@"r5-restore-exception:" stringByAppendingString:e.name]);}
}

// R5.2: this is a guarded layer-forwarding candidate, not keyboard-focus arbitration.
// Declarations/ivar are from iOS16-Runtime-Headers/UIKitCore; do not guess selectors.
static Ivar PVKeyboardPriorityIvar(id machine) {
 if(!machine)return NULL;
 Ivar field=class_getInstanceVariable(object_getClass(machine),"_prioritizedPresenter");
 const char *type=field?ivar_getTypeEncoding(field):NULL;
 return type&&type[0]=='@'?field:NULL;
}
static id PVKeyboardPriority(id machine) {
 Ivar field=PVKeyboardPriorityIvar(machine);
 return field?object_getIvar(machine,field):nil;
}
static void PVRestoreKeyboardProxy(id manager,id machine,id scene,id presenter,id previous) {
 @try {
  // Never clear a newer owner or restore an inactive/incompatible presenter.
  if(!manager||!machine||!presenter||PVKeyboardPriority(machine)!=presenter)return;
  if(![manager respondsToSelector:NSSelectorFromString(@"_stateMachineForScene:")]||
     ((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"_stateMachineForScene:"),scene)!=machine)return;
  if(![previous respondsToSelector:NSSelectorFromString(@"isActive")]||!((BOOL(*)(id,SEL))objc_msgSend)(previous,NSSelectorFromString(@"isActive")))previous=nil;
  if([manager respondsToSelector:NSSelectorFromString(@"scene:willPrioritizePresenter:")])
   ((void(*)(id,SEL,id,id))objc_msgSend)(manager,NSSelectorFromString(@"scene:willPrioritizePresenter:"),scene,previous);
  PVLog(@"r52-keyboard-proxy-owned-priority-restored");
 }@catch(NSException *e){PVLog([@"r52-keyboard-proxy-restore-exception:" stringByAppendingString:e.name]);}
}

@interface PVR529ActivityObserver : NSObject <FBSceneObserver>
@property(nonatomic,weak) PVSplitSession *owner;
@end

@interface PVSplitSession () <FBSceneObserver>
@property(nonatomic,strong) PVR529ActivityObserver *activityObserver;
@property(nonatomic) BOOL resumeAllowsForeground;
@property(nonatomic,strong) id<PVR5Scene> observedScene;
@property(nonatomic) PVSplitNativeActivity lastObservedActivity;
@property(nonatomic) BOOL observerCallbackSeen;
@property(nonatomic) BOOL nativeActivityNoticeQueued;
@property(nonatomic) NSUInteger nativeActivityNoticeSerial;
@property(nonatomic,strong) id keyboardProxyManager;
@property(nonatomic,strong) id keyboardProxyMachine;
@property(nonatomic,weak) id previousKeyboardPresenter;
@property(nonatomic,copy,readwrite) NSString *bundleID;
@property(nonatomic,readwrite,getter=isAttached) BOOL attached;
@property(nonatomic,strong) id<PVR5Scene> scene;
@property(nonatomic,strong) id<PVR5Settings> original;
@property(nonatomic,strong) NSDictionary<NSString *,NSValue *> *originalInsets;
@property(nonatomic,strong) id<PVR5Presenter> presenter;
@property(nonatomic,strong) id presentationManager;
@property(nonatomic,strong) UIView *hostView;
@property(nonatomic,weak) UIView *container;
@property(nonatomic,weak) UIView *keyboardTargetRegion;
@property(nonatomic,weak) UIView *keyboardOverlay;
@property(nonatomic) BOOL keyboardOppositeEnabled;
@property(nonatomic) UIInterfaceOrientation orientation;
@property(nonatomic) UIEdgeInsets insets;
@property(nonatomic) CGRect desiredFrame;
@property(nonatomic) CGRect committedFrame;
@property(nonatomic) UIInterfaceOrientation committedOrientation;
@property(nonatomic) UIEdgeInsets committedInsets;
@property(nonatomic) NSUInteger epoch;
@property(nonatomic) BOOL commitQueued;
@property(nonatomic) NSUInteger viewportCommitSerial;
@property(nonatomic,strong) NSArray *interactiveViewportScope;
@property(nonatomic,strong) NSArray *queuedViewportScope;
@property(nonatomic) BOOL viewportCommitDeferred;
@property(nonatomic) BOOL insetCommitted;
@property(nonatomic) BOOL focusRequested;
@property(nonatomic) NSTimeInterval keyboardDiagnosticStamp;
@property(nonatomic) CFTimeInterval presentationDiagnosticStamp;
@property(nonatomic) UIInterfaceOrientation presentationDiagnosticOrientation;
- (BOOL)flushViewportGeometryWithDiagnostic:(BOOL)diagnostic;
@property(nonatomic) BOOL initialPairStartPending;
@property(nonatomic) BOOL initialAttachCommitInProgress;
@property(nonatomic) BOOL initialDisplaySceneSubmitted;
@property(nonatomic) BOOL initialDisplayTransactionWaiting;
@property(nonatomic) BOOL initialDisplayTransactionCompleted;
@property(nonatomic) unsigned long long initialDisplayTransactionID;
@property(nonatomic) CFTimeInterval initialDisplayStartedAt;
@property(nonatomic) BOOL viewportGeometryPending;
@property(nonatomic) BOOL viewportTransitionInProgress;
@property(nonatomic) NSUInteger viewportTransitionSerial;
@property(nonatomic) CFTimeInterval viewportGeometryDeadline;
@property(nonatomic) BOOL pausedForSystemInterruption;
@property(nonatomic) BOOL resumingSystemInterruption;
@property(nonatomic,strong) UIView *resumeCover;
@property(nonatomic) NSUInteger resumeCoverSerial;
@property(nonatomic) BOOL resumeTransitionWaiting;
@property(nonatomic) BOOL resumeTransitionCompleted;
@property(nonatomic) NSUInteger resumeTransitionEpoch;
@property(nonatomic) unsigned long long resumeTransactionID;
@property(nonatomic) CFTimeInterval resumeStartedAt;
@property(nonatomic,strong) NSTimer *watchdog;
@property(nonatomic,copy) void (^startCompletion)(BOOL,NSString *);
- (BOOL)armVerifiedLease;
- (void)beginViewportGeometryReadback;
- (void)clearViewportGeometryReadback;
@end

@implementation PVSplitSession
- (instancetype)initWithBundleID:(NSString *)bundleID {
 if((self=[super init]))_bundleID=[bundleID copy];return self;
}
- (BOOL)configureNativePresentationContext {
 // R5.58: configure only this session's presenter, never manager defaults.
 __block BOOL configured=NO;
 void (^contextBlock)(id)=^(id context){
  if(!PVPresentationStyleSetterABI(context)||!PVMethods(context,@[@"setResizesHostedContext:",@"setClippingDisabled:"]))return;
  ((void(*)(id,SEL,unsigned long long))objc_msgSend)(context,NSSelectorFromString(@"setAppearanceStyle:"),2ULL);
  ((void(*)(id,SEL,BOOL))objc_msgSend)(context,NSSelectorFromString(@"setResizesHostedContext:"),YES);
  ((void(*)(id,SEL,BOOL))objc_msgSend)(context,NSSelectorFromString(@"setClippingDisabled:"),NO);
  unsigned long long style=0;configured=PVReadPresentationStyle(context,&style)&&style==2ULL;
 };
 if(![self.presenter respondsToSelector:NSSelectorFromString(@"modifyPresentationContext:")])return NO;
 ((void(*)(id,SEL,id))objc_msgSend)(self.presenter,NSSelectorFromString(@"modifyPresentationContext:"),contextBlock);
 return configured;
}
- (BOOL)presentationContractReady {
 unsigned long long presenterStyle=0,effectiveStyle=0;
 return PVReadPresentationStyle(PVObject(self.presenter,@"presentationContext"),&presenterStyle)&&presenterStyle==2ULL&&
        PVReadPresentationStyle(PVObject(self.hostView,@"currentPresentationContext"),&effectiveStyle)&&effectiveStyle==2ULL;
}
- (void)logNativePresentationContext:(NSString *)phase {
 // R5.59: sample BEFORE private getters and NSString/CGRect formatting, not in
 // the asynchronous disk logger. Boundary/error/rotation readbacks stay intact.
 CFTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 BOOL sampled=[phase isEqualToString:@"commit-submitted"]&&self.attached&&!self.resumingSystemInterruption&&!self.initialAttachCommitInProgress;
 if(sampled&&self.presentationDiagnosticStamp>0&&self.presentationDiagnosticOrientation==self.orientation&&now-self.presentationDiagnosticStamp<0.25)return;
 self.presentationDiagnosticStamp=now;self.presentationDiagnosticOrientation=self.orientation;
 // Read the attached view's effective context, not just the mutable input block.
 // These are necessary diagnostics, never a claim of pixel/touch verification.
 @try {
  id presenterContext=PVObject(self.presenter,@"presentationContext"),effectiveContext=PVObject(self.hostView,@"currentPresentationContext");
  unsigned long long presenterStyle=0,effectiveStyle=0;
  BOOL presenterKnown=PVReadPresentationStyle(presenterContext,&presenterStyle),effectiveKnown=PVReadPresentationStyle(effectiveContext,&effectiveStyle);
  id transformer=PVObject(effectiveContext,@"hostTransformer");CGAffineTransform hostTransform=CGAffineTransformIdentity;
  BOOL transformKnown=PVReadHostTransform(transformer,&hostTransform);
  id containerObject=PVObject(self.hostView,@"hostContainerView");UIView *nativeHost=[containerObject isKindOfClass:UIView.class]?containerObject:nil;
  UIWindow *window=self.container.window;SEL nativeSelector=NSSelectorFromString(@"pv_effectiveInterfaceOrientation");
  NSInteger native=[window respondsToSelector:nativeSelector]?((NSInteger(*)(id,SEL))objc_msgSend)(window,nativeSelector):UIInterfaceOrientationUnknown;
  id<PVR5Settings> settings=[self.scene settings];
  PVLog([NSString stringWithFormat:@"r558-scene-presentation-readback:%@ phase=%@ logical=%@ reference=%@ actual=%@ requestedOrientation=%ld sceneOrientation=%ld presenterStyleKnown=%d presenterStyle=%llu effectiveStyleKnown=%d effectiveStyle=%llu presentationBounds=%@ presentationFrame=%@ presentationTransform=%@ hostTransformerPresent=%d hostTransformKnown=%d hostTransform=%@ nativeHostPresent=%d nativeHostBounds=%@ nativeHostFrame=%@ nativeHostTransform=%@ windowNative=%ld sharedScene=%ld contract=%d pixel-ready-unverified",self.bundleID,phase,NSStringFromCGRect(self.container.bounds),NSStringFromCGRect(PVSceneReferenceFrame(self.container.bounds,self.orientation)),NSStringFromCGRect([settings frame]),(long)self.orientation,(long)[settings interfaceOrientation],presenterKnown,presenterStyle,effectiveKnown,effectiveStyle,NSStringFromCGRect(self.hostView.bounds),NSStringFromCGRect(self.hostView.frame),NSStringFromCGAffineTransform(self.hostView.transform),transformer!=nil,transformKnown,NSStringFromCGAffineTransform(hostTransform),nativeHost!=nil,NSStringFromCGRect(nativeHost.bounds),NSStringFromCGRect(nativeHost.frame),NSStringFromCGAffineTransform(nativeHost.transform),(long)native,(long)window.windowScene.interfaceOrientation,[self presentationContractReady]]);
 }@catch(NSException *exception){PVLog([@"r558-scene-presentation-diagnostic-exception:" stringByAppendingString:exception.name]);}
}
- (void)fail:(NSString *)message {
 NSAssert(NSThread.isMainThread,@"Scene operations are main-thread only");
 void (^completion)(BOOL,NSString *)=self.startCompletion;self.startCompletion=nil;
 void (^handler)(NSString *)=self.failureHandler;[self stop];
 PVLog([@"r5-session-failed:" stringByAppendingString:message]);
 if(completion)completion(NO,message);else if(handler)handler(message);
}
- (PVSplitNativeActivity)nativeSystemActivity {
 if(!self.attached||!self.scene)return PVSplitNativeActivityUnknown;
 @try {
  id<PVR5Settings> settings=[self.scene settings];
  if(![settings isForeground])return PVSplitNativeActivityBackground;
  return [settings deactivationReasons]!=0?PVSplitNativeActivityForegroundInactive:PVSplitNativeActivityForegroundActive;
 }@catch(NSException *exception){return PVSplitNativeActivityUnknown;}
}
- (BOOL)isTransientViewportGeometryReadbackPending {
 if(!self.attached||!self.scene||!self.container.window||self.container.window.hidden||self.hostView.superview!=self.container||!self.viewportGeometryPending||NSProcessInfo.processInfo.systemUptime>=self.viewportGeometryDeadline||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return NO;
 @try {
  id<PVR5Settings> settings=[self.scene settings];
  return [settings isForeground]&&[settings deactivationReasons]!=0;
 }@catch(NSException *exception){return NO;}
}
- (void)invalidateNativeActivityNotice {
 NSAssert(NSThread.isMainThread,@"Observer notice invalidation is main-thread only");
 self.nativeActivityNoticeSerial++;self.nativeActivityNoticeQueued=NO;
}
- (void)removeNativeActivityObserver {
 NSAssert(NSThread.isMainThread,@"Observer removal is main-thread only");
 [self invalidateNativeActivityNotice];
 self.activityObserver.owner=nil;
 if(self.observedScene&&self.activityObserver){@try{[self.observedScene removeObserver:self.activityObserver];}@catch(NSException *exception){PVLog(@"r529-scene-observer-remove-failed");}}
 self.activityObserver=nil;self.observedScene=nil;self.lastObservedActivity=PVSplitNativeActivityUnknown;self.observerCallbackSeen=NO;
}
- (void)registerNativeActivityObserver {
 if(self.observedScene==self.scene||!self.scene)return;
 [self removeNativeActivityObserver];
 for(NSString *name in @[@"addObserver:",@"removeObserver:"]){
  Method method=class_getInstanceMethod(object_getClass(self.scene),NSSelectorFromString(name));
  if(!method||method_getNumberOfArguments(method)!=3){PVLog(@"r529-scene-observer-unavailable-poll-fallback");return;}
  char type[32]={0};method_getReturnType(method,type,sizeof(type));if(type[0]!='v')return;
  method_getArgumentType(method,2,type,sizeof(type));if(type[0]!='@')return;
 }
 @try {
  self.activityObserver=[PVR529ActivityObserver new];self.activityObserver.owner=self;self.observedScene=self.scene;
  [self.scene addObserver:self.activityObserver];
  self.lastObservedActivity=[self nativeSystemActivity];
  PVLog([NSString stringWithFormat:@"r529-scene-observer-registered:%@ class=%@ state=%ld",self.bundleID,NSStringFromClass([self.scene class]),(long)self.lastObservedActivity]);
 }@catch(NSException *exception){[self removeNativeActivityObserver];PVLog(@"r529-scene-observer-unavailable-poll-fallback");}
}
- (void)queueNativeActivityInterruptionForScene:(id)scene {
 NSAssert(NSThread.isMainThread,@"Observer notices are main-thread only");
 if(!self.attached||scene!=self.scene||scene!=self.observedScene||!self.pausedForSystemInterruption||!self.interruptionHandler||self.nativeActivityNoticeQueued)return;
 // R5.31: never enter Controller restore/scene writes from an FBScene observer stack.
 self.nativeActivityNoticeQueued=YES;NSUInteger serial=++self.nativeActivityNoticeSerial,epoch=self.epoch;
 PVR529ActivityObserver *observer=self.activityObserver;__weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  // An obsolete block must not clear a newer generation's queued flag.
  if(!owner||owner.nativeActivityNoticeSerial!=serial)return;
  owner.nativeActivityNoticeQueued=NO;
  if(owner.epoch!=epoch||!owner.attached||owner.scene!=scene||owner.observedScene!=scene||owner.activityObserver!=observer||!owner.pausedForSystemInterruption||owner.resumingSystemInterruption||!owner.interruptionHandler)return;
  PVSplitNativeActivity state=[owner nativeSystemActivity];
  if(state!=PVSplitNativeActivityUnknown)owner.lastObservedActivity=state;
  // Controller re-reads both scenes, Home state, lock and system-panel ownership.
  PVLog([NSString stringWithFormat:@"r531-observer-notice-deferred:%@ state=%ld",owner.bundleID,(long)state]);
  owner.interruptionHandler(@"r531 deferred native scene activity changed");
 });
}
- (void)scene:(id)scene didApplyUpdateWithContext:(id)context {
 NSAssert(NSThread.isMainThread,@"Observer proxy must marshal callbacks to main");
 if(scene!=self.scene||scene!=self.observedScene||!self.attached)return;
 if(!self.observerCallbackSeen){self.observerCallbackSeen=YES;PVLog([@"r529-scene-observer-callback-seen:" stringByAppendingString:self.bundleID]);}
 if(self.resumingSystemInterruption)return;
 PVSplitNativeActivity state=[self nativeSystemActivity];
 if(state==PVSplitNativeActivityUnknown||state==self.lastObservedActivity)return;
 self.lastObservedActivity=state;
 PVLog([NSString stringWithFormat:@"r529-native-state:%@ state=%ld uptime=%.3f",self.bundleID,(long)state,NSProcessInfo.processInfo.systemUptime]);
 if(state==PVSplitNativeActivityForegroundInactive&&[self isTransientViewportGeometryReadbackPending]){PVLog([@"r552-geometry-inactive-deferred:" stringByAppendingString:self.bundleID]);return;}
 if(state!=PVSplitNativeActivityForegroundActive)[self pauseForSystemInterruption];
 if(state==PVSplitNativeActivityForegroundActive&&self.viewportCommitDeferred&&!self.pausedForSystemInterruption){
  // Queue, never synchronously mutate settings on a FrontBoard observer stack.
  [self updateViewportWithOrientation:self.orientation safeAreaInsets:self.insets];
 }
 if(self.pausedForSystemInterruption&&self.interruptionHandler)[self queueNativeActivityInterruptionForScene:scene];
}
- (void)prepareKeyboardProxy {
 @try {
  Class cls=NSClassFromString(@"_UISceneKeyboardProxyLayerForwardingManager");
  if(!PVMethods(cls,@[@"sharedInstance",@"supportsForwardingKeyboardLayers"])||!((BOOL(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"supportsForwardingKeyboardLayers"))){PVLog(@"r52-keyboard-proxy-unsupported-fixed-viewport");return;}
  id manager=PVObject(cls,@"sharedInstance");
  if(!PVMethods(manager,@[@"trackScene:",@"_stateMachineForScene:",@"scene:willPrioritizePresenter:",@"_updateKeyboardLayersForScene:"])){PVLog(@"r52-keyboard-proxy-incomplete-fixed-viewport");return;}
  id machine=((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"_stateMachineForScene:"),self.scene);
  if(!machine){
   ((void(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"trackScene:"),self.scene);
   machine=((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"_stateMachineForScene:"),self.scene);
  }
  if(!PVKeyboardPriorityIvar(machine)){PVLog(@"r52-keyboard-proxy-ownership-unreadable-fixed-viewport");return;}
  self.keyboardProxyManager=manager;self.keyboardProxyMachine=machine;
  self.previousKeyboardPresenter=PVKeyboardPriority(machine);
  PVLog([NSString stringWithFormat:@"r52-keyboard-proxy-tracked:%@ machine=%@",self.bundleID,NSStringFromClass([machine class])]);
 }@catch(NSException *e){PVLog([@"r52-keyboard-proxy-prepare-exception:" stringByAppendingString:e.name]);}
}
- (void)prioritizeKeyboardProxy:(NSString *)reason {
 @try {
  if(!self.keyboardProxyManager||!self.keyboardProxyMachine||!self.presenter)return;
  id currentMachine=((id(*)(id,SEL,id))objc_msgSend)(self.keyboardProxyManager,NSSelectorFromString(@"_stateMachineForScene:"),self.scene);
  if(currentMachine!=self.keyboardProxyMachine){PVLog(@"r52-keyboard-proxy-map-changed-no-write");return;}
  if(PVKeyboardPriority(currentMachine)!=self.presenter)
   ((void(*)(id,SEL,id,id))objc_msgSend)(self.keyboardProxyManager,NSSelectorFromString(@"scene:willPrioritizePresenter:"),self.scene,self.presenter);
  ((void(*)(id,SEL,id))objc_msgSend)(self.keyboardProxyManager,NSSelectorFromString(@"_updateKeyboardLayersForScene:"),self.scene);
  PVLog([NSString stringWithFormat:@"r52-keyboard-proxy-priority:%@ reason=%@ readback=%d keyboard-visibility-unverified",self.bundleID,reason,PVKeyboardPriority(currentMachine)==self.presenter]);
 }@catch(NSException *e){PVLog([@"r52-keyboard-proxy-priority-exception:" stringByAppendingString:e.name]);}
}
- (void)logKeyboardState:(NSString *)reason {
 // R5.33: diagnostics must not traverse/reposition remote keyboard hosts or read
 // FrontBoard settings from each will/did/change notification in an animation.
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(now-self.keyboardDiagnosticStamp<1.0)return;self.keyboardDiagnosticStamp=now;
 PVLog([NSString stringWithFormat:@"r533-keyboard-local-diagnostic:%@ reason=%@ attached=%d selected=%d host=%@ region=%@ committed=%@",self.bundleID,reason,self.attached,self.focusRequested,NSStringFromCGRect(self.hostView.bounds),NSStringFromCGRect(self.container.frame),NSStringFromCGRect(self.committedFrame)]);
}
- (id)matchingScene {
 id manager=PVObject(NSClassFromString(@"FBSceneManager"),@"sharedInstance");
 if(!PVMethods(manager,@[@"enumerateScenesWithBlock:"]))return nil;
 NSMutableArray *matches=[NSMutableArray new];NSString *bundle=self.bundleID;
 void (^visit)(id)=^(id candidate){
  id process=PVObject(candidate,@"clientProcess"),identity=PVObject(process,@"identity");
  id app=PVObject(process,@"bundleIdentifier")?:PVObject(identity,@"embeddedApplicationIdentifier");
  NSString *identifier=PVObject(candidate,@"identifier");BOOL exact=[app isKindOfClass:NSString.class]&&[app isEqualToString:bundle];
  if(!app&&[identifier isKindOfClass:NSString.class])exact=[identifier hasPrefix:[NSString stringWithFormat:@"sceneID:%@-",bundle]]||[identifier isEqualToString:bundle];
  if(exact&&![matches containsObject:candidate])[matches addObject:candidate];
 };
 ((void(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"enumerateScenesWithBlock:"),visit);
 PVLog([NSString stringWithFormat:@"r5-matching-scenes:%@ count=%lu",bundle,(unsigned long)matches.count]);
 return matches.count==1?matches.firstObject:nil;
}
- (void)startInContainer:(UIView *)container orientation:(UIInterfaceOrientation)orientation safeAreaInsets:(UIEdgeInsets)insets completion:(void (^)(BOOL,NSString *))completion {
 NSAssert(NSThread.isMainThread,@"Scene operations are main-thread only");[self stop];self.initialPairStartPending=YES;self.initialAttachCommitInProgress=NO;self.initialDisplaySceneSubmitted=NO;self.startCompletion=completion;
 @try{
  if(!UIApplication.sharedApplication.protectedDataAvailable){[self fail:@"设备未解锁，不建立应用场景"];return;}
  if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]||!container.window||!PVValidRect(container.bounds)){
   [self fail:@"分屏容器未进入 SpringBoard 窗口"];return;
  }
  id<PVR5Scene> scene=[self matchingScene];
  if(!PVMethods(scene,@[@"settings",@"updateSettings:withTransitionContext:completion:"])){
   [self fail:@"没有唯一可用的应用场景，请先全屏打开两个应用后返回；多场景不会猜选"];return;
  }
  id<PVR5Settings> original=[scene settings];id<PVR5Settings> mutable=[original mutableCopy];
  NSArray *required=@[@"frame",@"setFrame:",@"isForeground",@"setForeground:",@"interfaceOrientation",@"setInterfaceOrientation:",@"deactivationReasons",@"setDeactivationReasons:"];
  if(!PVMethods(mutable,required)||!PVValidRect([original frame])){[self fail:@"当前系统的场景几何或运行状态接口不兼容"];return;}
  self.scene=scene;self.original=[original copy];
  NSMutableDictionary *saved=[NSMutableDictionary new];
  for(NSString *getter in @[@"safeAreaInsetsPortrait",@"safeAreaInsetsPortraitUpsideDown",@"safeAreaInsetsLandscapeLeft",@"safeAreaInsetsLandscapeRight",@"peripheryInsets"]){
   if([original respondsToSelector:NSSelectorFromString(getter)]&&[mutable respondsToSelector:PVSetter(getter)])saved[getter]=[NSValue valueWithUIEdgeInsets:PVGetInsets(original,getter)];
  }
  self.originalInsets=saved;
  [self prepareKeyboardProxy];
  id manager=PVObject(scene,@"uiPresentationManager");
  if(!manager){
   Class managerClass=NSClassFromString(@"UIScenePresentationManager");
   if(self.keyboardProxyManager&&[managerClass instancesRespondToSelector:NSSelectorFromString(@"_initWithScene:keyboardProxyLayerManager:")])
    manager=[(id<PVR5ManagerInit>)[managerClass alloc] _initWithScene:scene keyboardProxyLayerManager:self.keyboardProxyManager];
   else if([managerClass instancesRespondToSelector:NSSelectorFromString(@"_initWithScene:")])manager=[(id<PVR5ManagerInit>)[managerClass alloc] _initWithScene:scene];
  }
  self.presentationManager=manager;
  if(![manager respondsToSelector:NSSelectorFromString(@"createPresenterWithIdentifier:")]){
   [self fail:@"此场景没有可用的原生呈现管理器；不会回退为图层截图宿主"];return;
  }
  NSString *identifier=[@"com.82flex.pv.r5." stringByAppendingString:NSUUID.UUID.UUIDString];
  id<PVR5Presenter> presenter=((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"createPresenterWithIdentifier:"),identifier);
  self.presenter=presenter;
  if(!PVMethods(presenter,@[@"presentationView",@"activate",@"deactivate",@"invalidate",@"isActive",@"isHosting",@"modifyPresentationContext:"])){
   [self fail:@"原生场景 presenter 不具备完整生命周期与宿主接口"];return;
  }
  if(![self configureNativePresentationContext]){[self fail:@"系统呈现上下文不支持原生方向模式与真实尺寸布局"];return;}
  UIView *view=[presenter presentationView];
  // Native _UIScenePresentationView owns _hitTest:... and the scene-host graph.
  // No screenshot, view-scale transform, fake interaction view, or event injection.
  if(![view isKindOfClass:UIView.class]){[self fail:@"系统未提供原生场景呈现视图"];return;}
  self.hostView=view;self.container=container;self.orientation=orientation;self.insets=insets;
  view.frame=container.bounds;view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
   view.clipsToBounds=YES;view.userInteractionEnabled=YES;
   if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){[self fail:@"首次启动被系统界面打断，已取消而非抢前台"];return;}
   // R5.64 candidate: settle the native host's local display transaction
   // before the first FrontBoard settings submission. This is NOT a pixel ack.
   NSUInteger startEpoch=self.epoch;
   __weak typeof(self) weakSelf=self;
   BOOL (^validStart)(PVSplitSession *)=^BOOL(PVSplitSession *owner){
    return owner&&owner.epoch==startEpoch&&owner.scene==scene&&owner.presenter==presenter&&owner.container==container&&owner.hostView==view&&owner.initialPairStartPending&&owner.startCompletion;
   };
   self.initialDisplayStartedAt=NSProcessInfo.processInfo.systemUptime;
   [self registerNativeActivityObserver];
   if(!validStart(self))return;
   [CATransaction begin];[CATransaction setDisableActions:YES];
   [CATransaction setCompletionBlock:^{
    dispatch_async(dispatch_get_main_queue(),^{
     typeof(self) owner=weakSelf;if(!validStart(owner))return;
     if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!container.window||container.window.hidden||view.superview!=container||!UIApplication.sharedApplication.protectedDataAvailable){[owner fail:@"首次显示交接被系统中断"];return;}
     @try{
      if(!owner.activityObserver||owner.observedScene!=scene){[owner fail:@"首次场景缺少事务观察器"];return;}
      unsigned long long prior=0;
      if(!PVReadTransactionID(scene,@"_transactionID",&prior)){[owner fail:@"首次场景事务接口不可用"];return;}
      PVLog([NSString stringWithFormat:@"r564-initial-display-committed:%@ pixel-ready-unverified",owner.bundleID]);
      owner.initialDisplayTransactionWaiting=YES;owner.initialDisplayTransactionCompleted=NO;owner.initialDisplayTransactionID=0;
      owner.initialAttachCommitInProgress=YES;
      BOOL submitted=[owner commitViewport];
      owner.initialAttachCommitInProgress=NO;
      if(!validStart(owner)||!submitted)return;
      unsigned long long transaction=0;
      if(!PVReadTransactionID(scene,@"_transactionID",&transaction)||transaction==prior){[owner fail:@"首次设置未产生新事务，已取消"];return;}
      owner.initialDisplayTransactionID=transaction;owner.initialDisplaySceneSubmitted=YES;
      PVLog([NSString stringWithFormat:@"r564-initial-transaction-submitted:%@ transaction=%llu pixel-ready-unverified",owner.bundleID,transaction]);
      [owner verifyStartWithEpoch:startEpoch attempt:0];
     }@catch(NSException *exception){if(validStart(owner)){owner.initialAttachCommitInProgress=NO;[owner fail:[@"首次显示交接异常：" stringByAppendingString:exception.name]];}}
    });
   }];
   @try{
    [container addSubview:view];[presenter activate];
    PVKeyboardPlacementRegister(view,container,self.scene);
    [view setNeedsLayout];[view layoutIfNeeded];
   }@finally{[CATransaction commit];}
   // A cancelled/never-completing local transaction must not leave starting=YES.
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(4.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
    typeof(self) owner=weakSelf;
    if(validStart(owner))[owner fail:@"首次显示或场景事务确认超时，已请求恢复原布局"];
   });
 }@catch(NSException *e){[self fail:[@"场景启动异常：" stringByAppendingString:e.name]];}
}
- (BOOL)commitViewport {
 if(!self.scene||!self.container)return NO;
 // During the provisional pair barrier, only startInContainer's one-shot
 // initial commit may foreground an unattached scene. Queued rotation/safe-area
 // geometry must not re-request foreground before the joint handoff.
 if(self.initialPairStartPending&&!self.initialAttachCommitInProgress&&!self.attached&&!self.resumingSystemInterruption){PVLog([@"r547-provisional-geometry-commit-blocked:" stringByAppendingString:self.bundleID]);return NO;}
 // R5.29: a queued pre-interruption geometry commit may not escape a later pause.
 if(self.pausedForSystemInterruption&&!self.resumingSystemInterruption)return NO;
 @try{
  if(self.attached&&(!self.resumingSystemInterruption||!self.resumeAllowsForeground)&&[self nativeSystemActivity]!=PVSplitNativeActivityForegroundActive){
   if([self isTransientViewportGeometryReadbackPending]){self.viewportCommitDeferred=YES;PVLog([@"r552-geometry-commit-deferred:" stringByAppendingString:self.bundleID]);return NO;}
   [self pauseForSystemInterruption];if(self.interruptionHandler)self.interruptionHandler(@"r529 native scene not active; geometry commit cancelled");return NO;
  }
   if(PVSystemSplitInterruptionActive()){
    if(!self.attached){[self fail:@"首次场景提交被系统面板取消"];return NO;}
   [self pauseForSystemInterruption];if(self.interruptionHandler)self.interruptionHandler(@"系统面板显示期间暂停场景更新");
   return NO;
  }
  if(!UIApplication.sharedApplication.protectedDataAvailable){[self fail:@"锁屏或受保护数据不可用，已停止分屏"];return NO;}
  if(![self presentationContractReady]){
   self.presentationDiagnosticStamp=0; // Reconfiguration forces a full next diagnostic.
   NSUInteger epoch=self.epoch;id scene=self.scene,presenter=self.presenter;UIView *container=self.container;
   BOOL configured=[self configureNativePresentationContext];
   // Context application is external and may re-enter pause/stop/restart.
   if(self.epoch!=epoch||self.scene!=scene||self.presenter!=presenter||self.container!=container)return NO;
   if((self.pausedForSystemInterruption&&!self.resumingSystemInterruption)||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){
    if(!self.attached)[self fail:@"首次场景呈现配置被系统界面取消"];
    return NO;
   }
   if(!configured){[self fail:@"原生场景呈现方向模式不可用，已停止而非叠加手工旋转"];return NO;}
  }
  CGRect frame=PVSceneReferenceFrame(self.container.bounds,self.orientation);
  if(!self.container.window||!PVValidRect(frame)){[self fail:@"分区尺寸无效或容器已离开屏幕"];return NO;}
  id<PVR5Settings> settings=[[self.scene settings] mutableCopy];
  if(self.attached&&(![settings isForeground]||[settings deactivationReasons]!=0)&&(!self.resumingSystemInterruption||!self.resumeAllowsForeground)){
   if([settings isForeground]&&[self isTransientViewportGeometryReadbackPending]){self.viewportCommitDeferred=YES;PVLog([@"r552-geometry-readback-commit-deferred:" stringByAppendingString:self.bundleID]);return NO;}
   [self pauseForSystemInterruption];if(self.interruptionHandler)self.interruptionHandler(@"r529 scene deactivated during geometry readback");return NO;
  }
  [settings setFrame:frame];[settings setInterfaceOrientation:self.orientation];
  // Only initial attachment or an explicit launcher tap may request foreground.
  if(!self.attached||(self.resumingSystemInterruption&&self.resumeAllowsForeground)){
   [settings setForeground:YES];[settings setDeactivationReasons:0];
  }
  NSString *getter=PVInsetGetter(self.orientation);
  if(self.originalInsets[getter])PVSetInsets(settings,getter,self.insets);
  if(self.originalInsets[@"peripheryInsets"])PVSetInsets(settings,@"peripheryInsets",self.insets);
  self.desiredFrame=frame;
  unsigned long long priorTransaction=0;
  if(self.resumingSystemInterruption){
   if(!self.activityObserver||self.observedScene!=self.scene||!PVReadTransactionID(self.scene,@"_transactionID",&priorTransaction)){[self fail:@"系统未提供可配对的恢复事务观察接口"];return NO;}
   self.resumeTransitionWaiting=YES;self.resumeTransitionCompleted=NO;self.resumeTransitionEpoch=self.epoch;self.resumeTransactionID=0;
  }
  if(self.attached&&!self.initialPairStartPending&&!self.resumingSystemInterruption&&
     (!self.insetCommitted||!PVNearRect(frame,self.committedFrame)||self.orientation!=self.committedOrientation||!UIEdgeInsetsEqualToEdgeInsets(self.insets,self.committedInsets))){
   // FBScene applies geometry asynchronously. Mark this before the external
   // submission so a reentrant lease check cannot mistake old bounds for loss.
   [self beginViewportGeometryReadback];
  }
  self.viewportCommitDeferred=NO;
  CFTimeInterval submitUptime=NSProcessInfo.processInfo.systemUptime;
  [self.scene updateSettings:settings withTransitionContext:nil completion:nil];
  double mainSubmitMs=(NSProcessInfo.processInfo.systemUptime-submitUptime)*1000.0;
  if(self.resumingSystemInterruption){
   unsigned long long submitted=0;
   if(!PVReadTransactionID(self.scene,@"_transactionID",&submitted)||submitted==priorTransaction){[self fail:@"恢复场景没有生成可确认的新事务"];return NO;}
   self.resumeTransactionID=submitted;
   PVLog([NSString stringWithFormat:@"r533-resume-transaction-submitted:%@ transaction=%llu cover=%d",self.bundleID,submitted,self.resumeCover!=nil]);
  }
  self.committedFrame=frame;self.committedOrientation=self.orientation;self.committedInsets=self.insets;self.insetCommitted=YES;
  self.hostView.frame=self.container.bounds;
  PVLog([NSString stringWithFormat:@"r5-region:%@ frame=%@ orientation=%ld space=scene-reference logical=%@ submitUptime=%.6f mainSubmitMs=%.3f",self.bundleID,NSStringFromCGRect(frame),(long)self.orientation,NSStringFromCGRect(self.container.bounds),submitUptime,mainSubmitMs]);
  [self logNativePresentationContext:@"commit-submitted"];
  return YES;
 }@catch(NSException *e){[self fail:[@"场景分区提交异常：" stringByAppendingString:e.name]];return NO;}
}
- (void)verifyStartWithEpoch:(NSUInteger)epoch attempt:(NSUInteger)attempt {
 __weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.10*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!owner||owner.epoch!=epoch||!owner.startCompletion)return;
  BOOL covered=PVSystemDeviceLocked()||PVSystemSplitInterruptionActive();
  if(covered&&!owner.attached){[owner fail:@"首次宿主确认被系统界面取消"];return;}
  if(owner.attached&&(covered||[owner nativeSystemActivity]!=PVSplitNativeActivityForegroundActive)){
   [owner clearResumeVisualState];[owner pauseForSystemInterruption];void (^interrupted)(BOOL,NSString *)=owner.startCompletion;owner.startCompletion=nil;
   if(interrupted)interrupted(NO,@"宿主确认期间再次收到系统中断，保留会话暂停");return;
  }
  @try{
   id<PVR5Settings> settings=[owner.scene settings];
   BOOL active=((BOOL(*)(id,SEL))objc_msgSend)(owner.presenter,NSSelectorFromString(@"isActive"));
   BOOL hosting=((BOOL(*)(id,SEL))objc_msgSend)(owner.presenter,NSSelectorFromString(@"isHosting"));
   BOOL committed=PVNearRect([settings frame],owner.desiredFrame)&&[settings isForeground]&&[settings deactivationReasons]==0&&[settings interfaceOrientation]==owner.orientation&&[owner presentationContractReady];
   BOOL transitionReady=!owner.resumeTransitionWaiting||(owner.resumeTransitionEpoch==epoch&&owner.resumeTransitionCompleted);
   if(!active||!hosting||!committed||!transitionReady){
    if(attempt<24){[owner verifyStartWithEpoch:epoch attempt:attempt+1];return;}
    [owner logNativePresentationContext:@"host-readback-timeout"];
    [owner fail:@"系统未确认分区场景、原生宿主或配对恢复事务，已请求恢复原布局"];return;
   }
   // R5.64: first wait for the local Core Animation display transaction,
   // then submit exactly one initial scene update and require its matching
   // FrontBoard completion before provisional host readiness. Neither event
   // proves remote pixels; both prevent treating submission/readback as completion.
   if(owner.initialDisplayTransactionWaiting&&!owner.initialDisplayTransactionCompleted){
    if(attempt<24){[owner verifyStartWithEpoch:epoch attempt:attempt+1];return;}
    [owner fail:@"首次场景事务未完成，已取消而非将宿主误判为可见"];return;
   }
   [owner logNativePresentationContext:owner.resumeTransitionWaiting?@"resume-host-readback":@"initial-host-readback"];
   if(owner.resumeTransitionWaiting){PVLog([NSString stringWithFormat:@"r533-native-cover-handoff:%@ elapsed=%.3f transaction-and-hosting-confirmed pixel-ready-unverified",owner.bundleID,NSProcessInfo.processInfo.systemUptime-owner.resumeStartedAt]);[owner clearResumeVisualState];}
   owner.attached=YES;owner.pausedForSystemInterruption=NO;
   // R5.46: an individual hosting acknowledgement is provisional until BOTH
   // panes pass the Controller barrier. Do not arm a lease that can pause A
   // while B is still starting and leave that pause hidden by starting=YES.
   if(!owner.initialPairStartPending&&![owner armVerifiedLease]){
    if(owner.epoch!=epoch||!owner.startCompletion)return;
    [owner clearResumeVisualState];[owner pauseForSystemInterruption];
    void (^interrupted)(BOOL,NSString *)=owner.startCompletion;owner.startCompletion=nil;
    if(interrupted)interrupted(NO,@"宿主在运行监控交接时再次中断，继续暂停");return;
   }
   void (^done)(BOOL,NSString *)=owner.startCompletion;owner.startCompletion=nil;
   if(owner.initialPairStartPending)PVLog([@"r546-initial-host-provisional:" stringByAppendingString:owner.bundleID]);
   if(done)done(YES,owner.initialPairStartPending?@"单应用宿主初步就绪，等待双应用联合确认":@"原生 presenter 已 hosting，场景尺寸已读回；实机输入与刷新仍需验收");
  }@catch(NSException *e){[owner fail:[@"场景确认异常：" stringByAppendingString:e.name]];}
 });
}
- (BOOL)armVerifiedLease {
 // External observer/keyboard calls may re-enter pause, stop or a new epoch.
 NSUInteger epoch=self.epoch;id scene=self.scene,presenter=self.presenter;
 [self registerNativeActivityObserver];
 if(self.epoch!=epoch||self.scene!=scene||self.presenter!=presenter||!self.attached||self.pausedForSystemInterruption)return NO;
 self.lastObservedActivity=[self nativeSystemActivity];
 if(self.lastObservedActivity!=PVSplitNativeActivityForegroundActive)return NO;
 [self prioritizeKeyboardProxy:@"hosting-confirmed"];
 if(self.epoch!=epoch||self.scene!=scene||self.presenter!=presenter||!self.attached||self.pausedForSystemInterruption||[self nativeSystemActivity]!=PVSplitNativeActivityForegroundActive)return NO;
 [self.watchdog invalidate];__weak typeof(self) weakSelf=self;
 self.watchdog=[NSTimer timerWithTimeInterval:0.75 repeats:YES block:^(NSTimer *timer){[weakSelf checkLease];}];
 [NSRunLoop.mainRunLoop addTimer:self.watchdog forMode:NSRunLoopCommonModes];return YES;
}
- (BOOL)initialPairHostReady {
 NSAssert(NSThread.isMainThread,@"Initial pair readback is main-thread only");
 if(!self.attached||self.startCompletion||self.commitQueued||self.pausedForSystemInterruption||self.resumingSystemInterruption)return NO;
 if(self.initialPairStartPending&&(!self.initialDisplaySceneSubmitted||!self.initialDisplayTransactionID||!self.initialDisplayTransactionCompleted))return NO;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!UIApplication.sharedApplication.protectedDataAvailable)return NO;
 if(!self.scene||!self.presenter||!self.container.window||self.container.window.hidden||self.hostView.superview!=self.container||self.hostView.hidden||!PVValidRect(self.container.bounds))return NO;
 @try {
  id<PVR5Settings> settings=[self.scene settings];
  BOOL active=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isActive"));
  BOOL hosting=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isHosting"));
  CGRect frame=PVSceneReferenceFrame(self.container.bounds,self.orientation);
  return active&&hosting&&[self presentationContractReady]&&[settings isForeground]&&[settings deactivationReasons]==0&&[settings interfaceOrientation]==self.orientation&&PVNearRect([settings frame],self.desiredFrame)&&PVNearRect(self.desiredFrame,frame)&&PVNearRect(self.hostView.frame,self.container.bounds);
 }@catch(NSException *exception){PVLog([@"r546-pair-readback-exception:" stringByAppendingString:exception.name]);return NO;}
}
- (BOOL)finishInitialPairStart {
 NSAssert(NSThread.isMainThread,@"Initial pair handoff is main-thread only");
 if(!self.initialPairStartPending||![self initialPairHostReady])return NO;
 NSUInteger epoch=self.epoch;id scene=self.scene,presenter=self.presenter;
 if(![self armVerifiedLease])return NO;
 if(self.epoch!=epoch||self.scene!=scene||self.presenter!=presenter||!self.initialPairStartPending||![self initialPairHostReady])return NO;
 self.initialPairStartPending=NO;self.initialDisplayTransactionWaiting=NO;
 PVLog([@"r546-initial-pair-lease-armed:" stringByAppendingString:self.bundleID]);return YES;
}
- (void)beginViewportGeometryReadback {
 // One fixed budget for this batch: repeated layout/inset writes do not extend
 // it indefinitely. Only an actual native-host readback can finish the batch.
 if(self.viewportGeometryPending)return;
 self.viewportGeometryPending=YES;
 self.viewportGeometryDeadline=NSProcessInfo.processInfo.systemUptime+2.0;
 PVLog([@"r547-geometry-readback-begin:" stringByAppendingString:self.bundleID]);
}
- (NSUInteger)beginViewportTransition {
 NSAssert(NSThread.isMainThread,@"Viewport transitions are main-thread only");
 if(!self.attached||self.initialPairStartPending||self.pausedForSystemInterruption)return 0;
 [self beginViewportGeometryReadback];self.viewportTransitionInProgress=YES;
 return ++self.viewportTransitionSerial;
}
- (void)endViewportTransition:(NSUInteger)serial {
 NSAssert(NSThread.isMainThread,@"Viewport transitions are main-thread only");
 if(!serial||serial!=self.viewportTransitionSerial)return;
 self.viewportTransitionInProgress=NO;
 // The next queued geometry commit still needs native readback; do not claim
 // remote pixels or release the budget merely because UIKit finished animating.
 PVLog([@"r547-rotation-local-completion:" stringByAppendingString:self.bundleID]);
}
- (void)clearViewportGeometryReadback {
 self.viewportTransitionSerial++;self.viewportTransitionInProgress=NO;
 self.viewportGeometryPending=NO;self.viewportGeometryDeadline=0;self.viewportCommitDeferred=NO;
}
- (UIView *)newSwapCoverView {
 NSAssert(NSThread.isMainThread,@"Swap covers are main-thread only");
 if(!self.attached||self.pausedForSystemInterruption||self.resumingSystemInterruption||!self.presenter||!self.hostView||self.hostView.hidden||!self.container.window||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!UIApplication.sharedApplication.protectedDataAvailable)return nil;
 @try {
  SEL selector=@selector(newSnapshotPresentationView);
  if(![self.presenter respondsToSelector:selector]){PVLog([@"r554-swap-cover-unavailable:" stringByAppendingString:self.bundleID]);return nil;}
  UIView *cover=[self.presenter newSnapshotPresentationView];
  Class snapshotClass=NSClassFromString(@"_UISceneSnapshotPresentationView");
  id snapshot=PVObject(cover,@"sceneSnapshot");
  if(!cover||![cover isKindOfClass:UIView.class]||!snapshot||!snapshotClass||![cover isKindOfClass:snapshotClass]||cover==self.hostView||cover.superview){
   PVLog([@"r554-swap-cover-rejected:" stringByAppendingString:self.bundleID]);return nil;
  }
  if([snapshot respondsToSelector:NSSelectorFromString(@"hasProtectedContent")]&&((BOOL(*)(id,SEL))objc_msgSend)(snapshot,NSSelectorFromString(@"hasProtectedContent"))){
   PVLog([@"r554-swap-cover-protected:" stringByAppendingString:self.bundleID]);return nil;
  }
  cover.userInteractionEnabled=NO;cover.accessibilityElementsHidden=YES;cover.clipsToBounds=YES;
  PVLog([@"r554-swap-cover-staged:" stringByAppendingString:self.bundleID]);
  return cover;
 }@catch(NSException *exception){PVLog([NSString stringWithFormat:@"r554-swap-cover-exception:%@ %@",self.bundleID,exception.name]);return nil;}
}
- (BOOL)viewportGeometryReadyForSwap {
 NSAssert(NSThread.isMainThread,@"Swap geometry readback is main-thread only");
 if(!self.attached||self.pausedForSystemInterruption||self.resumingSystemInterruption||self.commitQueued||self.viewportCommitDeferred||self.viewportTransitionInProgress||!self.scene||!self.presenter||!self.container||!self.hostView||self.hostView.superview!=self.container||!self.container.window)return NO;
 @try {
  id<PVR5Settings> settings=[self.scene settings];
  BOOL active=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isActive"));
  BOOL hosting=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isHosting"));
  CGRect frame=PVSceneReferenceFrame(self.container.bounds,self.orientation);
  BOOL ready=active&&hosting&&[self presentationContractReady]&&[settings isForeground]&&[settings deactivationReasons]==0&&[settings interfaceOrientation]==self.orientation&&PVNearRect([settings frame],frame)&&PVNearRect(self.hostView.frame,self.container.bounds);
  if(ready)[self logNativePresentationContext:@"swap-host-readback"];
  return ready;
 }@catch(NSException *exception){return NO;}
}
- (void)updateViewportWithOrientation:(UIInterfaceOrientation)orientation safeAreaInsets:(UIEdgeInsets)insets {
 NSArray *scope=_interactiveViewportScope;
 BOOL (^scopeAlive)(void)=scope.firstObject;
 if(scopeAlive&&!scopeAlive())return;
 NSUInteger entryEpoch=_epoch;id entryScene=_scene;UIView *entryContainer=_container;
 if(!self.scene||!self.container||(self.pausedForSystemInterruption&&!self.resumingSystemInterruption))return;
 self.orientation=orientation;self.insets=insets;
 if(!PVNearRect(self.hostView.frame,self.container.bounds))self.hostView.frame=self.container.bounds;
 CGRect frame=PVSceneReferenceFrame(self.container.bounds,self.orientation);
 // Host setters/getters may reenter a NEW owner. Old stacks cannot retire it.
 if(_epoch!=entryEpoch||_scene!=entryScene||_container!=entryContainer||_interactiveViewportScope!=scope||(scopeAlive&&!scopeAlive()))return;
 if(_commitQueued&&_queuedViewportScope==scope)return;
 // A different owner (including ordinary nil scope) gets its own serial.
 if(_commitQueued){_viewportCommitSerial++;_commitQueued=NO;_queuedViewportScope=nil;}
 // R5.7: an inset-only change (keyboard occluding the focused pane) must commit too.
 if(PVNearRect(frame,self.committedFrame)&&orientation==self.committedOrientation&&UIEdgeInsetsEqualToEdgeInsets(insets,self.committedInsets)&&self.insetCommitted){self.viewportCommitDeferred=NO;return;}
 // R5.33: ordinary geometry still coalesces to the next main-queue turn.
 self.commitQueued=YES;_queuedViewportScope=scope;
 NSUInteger epoch=self.epoch,serial=++self.viewportCommitSerial;__weak typeof(self) weakSelf=self;
 // R559: interactive geometry has NO asynchronous submission permission.
 // Only a matching synchronous claim may submit it, even under nested drain.
 if(scope)return;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!owner||owner.epoch!=epoch||owner.viewportCommitSerial!=serial||!owner.commitQueued||owner->_queuedViewportScope)return;
  owner.commitQueued=NO;[owner commitViewport];
 });
}
- (BOOL)flushPendingViewportGeometry {
 return [self flushViewportGeometryWithDiagnostic:YES];
}
- (id)beginInteractiveViewportGeometryScope:(BOOL (^)(void))guard {
 NSArray *scope=@[[guard copy],_interactiveViewportScope?:NSNull.null];
 _interactiveViewportScope=scope;return scope;
}
- (void)endInteractiveViewportGeometryScope:(id)scope {
 // Drop ONLY this apply's unclaimed/reentrant work, never a newer owner's queue.
 if(_commitQueued&&_queuedViewportScope==scope){_viewportCommitSerial++;_commitQueued=NO;_queuedViewportScope=nil;}
 if(_interactiveViewportScope!=scope)return;
 id previous=_interactiveViewportScope[1];_interactiveViewportScope=previous==NSNull.null?nil:previous;
}
- (PVViewportGeometryTicket)claimPendingInteractiveViewportGeometry {
 // Deliberately ivar-only: no getters, logs, UIKit or scene calls between A/B claims.
 PVViewportGeometryTicket ticket={_epoch,++_viewportCommitSerial,_commitQueued,YES};
 _commitQueued=NO;_queuedViewportScope=nil;return ticket;
}
- (PVViewportGeometryTicket)claimPendingInteractiveViewportGeometryForScope:(id)scope {
 // An old apply cannot take a newer scope's pending target, even during reentry.
 if(_interactiveViewportScope!=scope||(_commitQueued&&_queuedViewportScope!=scope))return (PVViewportGeometryTicket){0,0,NO,NO};
 PVViewportGeometryTicket ticket={_epoch,++_viewportCommitSerial,_commitQueued,YES};
 _commitQueued=NO;_queuedViewportScope=nil;return ticket;
}
- (BOOL)isInteractiveViewportEligible {
 NSUInteger epoch=_epoch;id scene=_scene;UIView *container=_container;
 BOOL eligible=self.attached&&!self.initialPairStartPending&&!self.pausedForSystemInterruption&&!self.resumingSystemInterruption&&self.presenter&&self.hostView&&self.hostView.superview==container&&container.window&&!container.window.hidden&&UIApplication.sharedApplication.protectedDataAvailable&&!PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive();
 PVSplitNativeActivity activity=eligible?[self nativeSystemActivity]:PVSplitNativeActivityUnknown;
 // Preserve the existing bounded geometry-readback grace. This query never
 // foregrounds a scene; commitViewport still defers real inactive submissions.
 eligible=eligible&&(activity==PVSplitNativeActivityForegroundActive||(activity==PVSplitNativeActivityForegroundInactive&&[self isTransientViewportGeometryReadbackPending]));
 return eligible&&_epoch==epoch&&_scene==scene&&_container==container&&_attached&&!_pausedForSystemInterruption&&!_resumingSystemInterruption;
}
- (BOOL)commitClaimedInteractiveViewportGeometry:(PVViewportGeometryTicket)ticket final:(BOOL)final {
 NSAssert(NSThread.isMainThread,@"Interactive viewport flush is main-thread only");
 if(!ticket.owned||ticket.epoch!=_epoch||ticket.serial!=_viewportCommitSerial||_commitQueued)return NO;
 if(![self isInteractiveViewportEligible])return NO;
 // An external eligibility getter may have reentered a newer generation.
 if(!ticket.owned||ticket.epoch!=_epoch||ticket.serial!=_viewportCommitSerial||_commitQueued)return NO;
 NSUInteger epoch=_epoch;id scene=_scene;UIView *container=_container;
 _viewportCommitSerial++; // consume only THIS claim before the external commit
 BOOL submitted=!ticket.pending||[self commitViewport];
 if(!submitted||self.epoch!=epoch||self.scene!=scene||self.container!=container||!self.attached||self.pausedForSystemInterruption||self.resumingSystemInterruption||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return NO;
 if(final)[self logNativePresentationContext:@"divider-final-submitted"];
 return YES;
}
- (BOOL)flushViewportGeometryWithDiagnostic:(BOOL)diagnostic {
 NSAssert(NSThread.isMainThread,@"Viewport flush is main-thread only");
 if(!self.commitQueued)return YES;
 if(_queuedViewportScope)return NO; // Interactive targets belong only to their claimed pair chain.
 if(!self.attached||self.initialPairStartPending||self.pausedForSystemInterruption||self.resumingSystemInterruption||!self.container.window||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return NO;
 // Retire the already queued block BEFORE any external, reentrant scene call.
 self.viewportCommitSerial++;self.commitQueued=NO;
 BOOL submitted=[self commitViewport];
 if(diagnostic)PVLog([NSString stringWithFormat:@"r552-swap-geometry-flush:%@ submitted=%d pixel-ready-unverified",self.bundleID,submitted]);
 return submitted;
}
- (void)checkLease {
 if(!self.attached||self.pausedForSystemInterruption)return;
 PVKeyboardPlacementRefresh(self.hostView);
 @try{
  id<PVR5Settings> settings=[self.scene settings];
  if(PVSystemDeviceLocked()||!self.container.window||self.hostView.superview!=self.container){[self fail:@"设备锁定或应用分区已脱离屏幕"];return;}
  // Control Center / Notification Center own the temporary scene interruption.
  // Preserve the native presenter instead of releasing its scene lease.
  if(PVSystemSplitInterruptionActive()){
   [self pauseForSystemInterruption];
   if(self.interruptionHandler)self.interruptionHandler(@"系统界面暂时覆盖分屏");
   return;
  }
  if(![settings isForeground]){
   [self pauseForSystemInterruption];
   if(self.interruptionHandler)self.interruptionHandler(@"系统手势暂时离开分屏场景");
   else [self fail:@"系统收回原生应用宿主；未配置可恢复的系统中断处理器"];
   return;
  }
  if([settings deactivationReasons]!=0){
   if([self isTransientViewportGeometryReadbackPending]){PVLog([@"r552-lease-inactive-geometry-wait:" stringByAppendingString:self.bundleID]);return;}
   [self pauseForSystemInterruption];
   if(self.interruptionHandler)self.interruptionHandler(@"系统手势暂时离开分屏场景");
   else [self fail:@"系统收回原生应用宿主；未配置可恢复的系统中断处理器"];
   return;
  }
  if(self.viewportCommitDeferred){
   // Only reached after lock/panel/background/deactivation checks. A natural
   // active readback retries the latest geometry without requesting foreground.
   [self updateViewportWithOrientation:self.orientation safeAreaInsets:self.insets];return;
  }
  // A coalesced commit cannot conceal lock/panel/background or indefinitely
  // bypass the fixed geometry budget while layout keeps submitting work.
  if(self.commitQueued&&!self.viewportGeometryPending)return;
  BOOL active=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isActive"));
  BOOL hosting=((BOOL(*)(id,SEL))objc_msgSend)(self.presenter,NSSelectorFromString(@"isHosting"));
  BOOL geometryMatches=PVNearRect([settings frame],self.desiredFrame)&&[settings interfaceOrientation]==self.orientation&&[self presentationContractReady];
  if(self.viewportGeometryPending){
   if(active&&hosting&&geometryMatches&&!self.viewportTransitionInProgress){
    [self clearViewportGeometryReadback];
    [self logNativePresentationContext:@"geometry-host-readback"];
    PVLog([@"r547-geometry-readback-confirmed:" stringByAppendingString:self.bundleID]);
   }else if(NSProcessInfo.processInfo.systemUptime<self.viewportGeometryDeadline){
    // Lock, ownership, system-panel and foreground checks above ALWAYS win.
    // This is only a bounded geometry/hosting settle window, never a retrying
    // foreground request or a permanent exemption from native-host validation.
    PVLog([@"r547-geometry-readback-wait:" stringByAppendingString:self.bundleID]);return;
   }else{
    [self clearViewportGeometryReadback];
    PVLog([@"r547-geometry-readback-expired:" stringByAppendingString:self.bundleID]);
   }
  }
  if(!active||!hosting||!geometryMatches)
   [self fail:@"系统已收回原生应用宿主；停止而不是循环强抢前台"];
 }@catch(NSException *e){[self fail:[@"运行状态检查异常：" stringByAppendingString:e.name]];}
}
- (void)clearResumeVisualState {
 NSAssert(NSThread.isMainThread,@"Resume visuals are main-thread only");
 self.resumeCoverSerial++;self.resumeTransitionWaiting=NO;self.resumeTransitionCompleted=NO;self.resumeTransactionID=0;
 @try{[self.resumeCover removeFromSuperview];}@catch(NSException *exception){PVLog(@"r533-native-cover-cleanup-exception");}
 self.resumeCover=nil;
}
- (void)queueResumeCoverCapture {
 // FBScene observer paths may reach pause synchronously. Capture/UIView writes
 // always happen on a later turn and never submit a FrontBoard settings update.
 NSUInteger serial=++self.resumeCoverSerial,epoch=self.epoch;
 id scene=self.scene;PVR529ActivityObserver *observer=self.activityObserver;
 __weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  if(!owner||owner.epoch!=epoch||owner.resumeCoverSerial!=serial||owner.scene!=scene||owner.activityObserver!=observer||!owner.attached||!owner.pausedForSystemInterruption||owner.resumingSystemInterruption||owner.startCompletion)return;
  if(PVSystemDeviceLocked()||!UIApplication.sharedApplication.protectedDataAvailable||!owner.container.window||owner.hostView.superview!=owner.container)return;
  @try {
   if(![owner.presenter respondsToSelector:@selector(newSnapshotPresentationView)]){PVLog(@"r533-native-cover-unavailable");return;}
   UIView *cover=[owner.presenter newSnapshotPresentationView];
   Class cls=NSClassFromString(@"_UISceneSnapshotPresentationView");
   id snapshot=PVObject(cover,@"sceneSnapshot");
   if(!cls||![cover isKindOfClass:cls]||!snapshot||cover==owner.hostView||cover.superview){PVLog(@"r533-native-cover-rejected-not-static-snapshot");return;}
   if([snapshot respondsToSelector:NSSelectorFromString(@"hasProtectedContent")]&&((BOOL(*)(id,SEL))objc_msgSend)(snapshot,NSSelectorFromString(@"hasProtectedContent"))){PVLog(@"r533-native-cover-protected-content-skipped");return;}
   [owner.resumeCover removeFromSuperview];
   cover.frame=owner.container.bounds;cover.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
   cover.userInteractionEnabled=NO;cover.accessibilityElementsHidden=YES;cover.clipsToBounds=YES;
   [owner.container addSubview:cover];owner.resumeCover=cover;
   PVLog([NSString stringWithFormat:@"r533-native-cover-staged:%@ native-host-retained=1",owner.bundleID]);
  }@catch(NSException *exception){PVLog([@"r533-native-cover-exception:" stringByAppendingString:exception.name]);}
 });
}
- (void)scene:(id)scene didCompleteUpdateWithContext:(id)context error:(NSError *)error {
 NSAssert(NSThread.isMainThread,@"Completion proxy must defer to main");
 if(scene!=self.scene||scene!=self.observedScene||!self.startCompletion)return;
 if(self.resumeTransitionWaiting&&(!self.attached||self.resumeTransitionEpoch!=self.epoch))return;
 if(!self.resumeTransitionWaiting&&(!self.initialPairStartPending||!self.initialDisplayTransactionWaiting))return;
 @try {
  unsigned long long transaction=0;
  unsigned long long expected=self.resumeTransitionWaiting?self.resumeTransactionID:self.initialDisplayTransactionID;
  if(!PVReadTransactionID(context,@"transactionID",&transaction)||!expected||transaction!=expected)return;
  if(error){[self fail:[(self.resumeTransitionWaiting?@"恢复场景事务失败：":@"首次场景事务失败：") stringByAppendingString:error.localizedDescription?:@"unknown"]];return;}
  id<PVR5Settings> settings=PVObject(context,@"settings");
  if(!settings||!PVNearRect([settings frame],self.desiredFrame)||[settings interfaceOrientation]!=self.orientation||![settings isForeground]||[settings deactivationReasons]!=0)return;
  if(self.initialDisplayTransactionWaiting){
   self.initialDisplayTransactionCompleted=YES;
   PVLog([NSString stringWithFormat:@"r564-initial-transaction-completed:%@ transaction=%llu elapsed=%.3f pixel-ready-unverified",self.bundleID,transaction,NSProcessInfo.processInfo.systemUptime-self.initialDisplayStartedAt]);
   return;
  }
  self.resumeTransitionCompleted=YES;
  PVLog([NSString stringWithFormat:@"r533-resume-transaction-completed:%@ transaction=%llu elapsed=%.3f pixel-ready-unverified",self.bundleID,transaction,NSProcessInfo.processInfo.systemUptime-self.resumeStartedAt]);
 }@catch(NSException *exception){PVLog([@"r533-completion-readback-exception:" stringByAppendingString:exception.name]);}
}
- (void)pauseForSystemInterruption {
 NSAssert(NSThread.isMainThread,@"Scene operations are main-thread only");
 [self clearViewportGeometryReadback];
 if(!self.attached||self.pausedForSystemInterruption)return;
 self.pausedForSystemInterruption=YES;[self.watchdog invalidate];self.watchdog=nil;
 self.resumeTransitionWaiting=NO;self.resumeTransitionCompleted=NO;
 // A provisional initial host has no displayed-frame guarantee to snapshot.
 if(!self.initialPairStartPending)[self queueResumeCoverCapture];
 PVLog([NSString stringWithFormat:@"r525-scene-lease-paused:%@",self.bundleID]);
}
- (BOOL)requiresExplicitResumeAfterSystemInterruption {
 if(!self.scene)return YES;
 @try{id<PVR5Settings> settings=[self.scene settings];return ![settings isForeground]||[settings deactivationReasons]!=0;}
 @catch(NSException *e){PVLog([@"r525-scene-resume-state-exception:" stringByAppendingString:e.name]);return YES;}
}
- (void)resumeAfterSystemInterruption:(void (^)(BOOL,NSString *))completion {
 [self resumeSystemInterruptionAllowForeground:YES completion:completion];
}
- (void)resumeForegroundAfterSystemInterruption:(void (^)(BOOL,NSString *))completion {
 [self resumeSystemInterruptionAllowForeground:NO completion:completion];
}
- (void)resumeSystemInterruptionAllowForeground:(BOOL)allow completion:(void (^)(BOOL,NSString *))completion {
 NSAssert(NSThread.isMainThread,@"Scene operations are main-thread only");
 if(!self.attached||!self.pausedForSystemInterruption||!self.scene||!self.container||!self.presenter){if(completion)completion(NO,@"分屏会话已失效");return;}
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){if(completion)completion(NO,@"设备锁定或系统面板仍在显示");return;}
 if(!allow&&[self nativeSystemActivity]!=PVSplitNativeActivityForegroundActive){if(completion)completion(NO,@"系统场景尚未恢复活跃，继续暂停");return;}
 [self invalidateNativeActivityNotice];
 self.epoch++;self.viewportCommitSerial++;self.commitQueued=NO;self.startCompletion=[completion copy];self.resumingSystemInterruption=YES;self.resumeAllowsForeground=allow;
 self.resumeCoverSerial++;self.resumeStartedAt=NSProcessInfo.processInfo.systemUptime;
 @try{
  [self.presenter activate];BOOL committed=[self commitViewport];self.resumingSystemInterruption=NO;self.resumeAllowsForeground=NO;
  if(!committed){[self clearResumeVisualState];void (^pending)(BOOL,NSString *)=self.startCompletion;self.startCompletion=nil;if(pending)pending(NO,@"场景再次中断，未提交前台设置");return;}
  [self verifyStartWithEpoch:self.epoch attempt:0];
 }@catch(NSException *e){self.resumingSystemInterruption=NO;self.resumeAllowsForeground=NO;[self fail:[@"系统中断恢复异常：" stringByAppendingString:e.name]];}
}
- (void)setFocused:(BOOL)focused {
 if(!self.attached||self.focusRequested==focused)return;self.focusRequested=focused;
 // Native hit-testing retains remote text-input ownership. Do not steal its responder.
 if(focused)[self prioritizeKeyboardProxy:@"region-selected"];
 PVKeyboardPlacementConfigureOpposite(self.hostView,self.keyboardTargetRegion,self.keyboardOverlay,self.keyboardOppositeEnabled&&focused);
 PVLog([NSString stringWithFormat:@"r52-touch-region:%@ selected=%d keyboard-routing-unverified",self.bundleID,focused]);
}
- (void)setKeyboardOppositeTarget:(UIView *)targetRegion overlay:(UIView *)overlay active:(BOOL)active {
 if(!NSThread.isMainThread){__weak typeof(self) weakSelf=self;dispatch_async(dispatch_get_main_queue(),^{[weakSelf setKeyboardOppositeTarget:targetRegion overlay:overlay active:active];});return;}
 if(self.keyboardTargetRegion==targetRegion&&self.keyboardOverlay==overlay&&self.keyboardOppositeEnabled==active)return;
 self.keyboardTargetRegion=targetRegion;self.keyboardOverlay=overlay;self.keyboardOppositeEnabled=active;
 if(self.hostView)PVKeyboardPlacementConfigureOpposite(self.hostView,targetRegion,overlay,active&&self.focusRequested);
 PVLog([NSString stringWithFormat:@"r54-keyboard-target:%@ opposite=%@ active=%d focus=%d",self.bundleID,NSStringFromCGRect(targetRegion.frame),active,self.focusRequested]);
}
- (void)stop {
 NSAssert(NSThread.isMainThread,@"Scene operations are main-thread only");
 [self clearViewportGeometryReadback];
 [self clearResumeVisualState];
 [self removeNativeActivityObserver];
 self.epoch++;self.viewportCommitSerial++;self.commitQueued=NO;self.attached=NO;self.focusRequested=NO;
 self.initialPairStartPending=NO;self.initialAttachCommitInProgress=NO;self.initialDisplaySceneSubmitted=NO;
 self.initialDisplayTransactionWaiting=NO;self.initialDisplayTransactionCompleted=NO;self.initialDisplayTransactionID=0;
 self.pausedForSystemInterruption=NO;
 self.resumingSystemInterruption=NO;self.resumeAllowsForeground=NO;
 [self.watchdog invalidate];self.watchdog=nil;
 void (^completion)(BOOL,NSString *)=self.startCompletion;self.startCompletion=nil;
 PVRestoreKeyboardProxy(self.keyboardProxyManager,self.keyboardProxyMachine,self.scene,self.presenter,self.previousKeyboardPresenter);
 self.keyboardProxyManager=nil;self.keyboardProxyMachine=nil;self.previousKeyboardPresenter=nil;
 PVReleaseLease(self.scene,self.original,self.originalInsets,self.presenter,self.hostView);
 self.scene=nil;self.original=nil;self.originalInsets=nil;self.presenter=nil;self.presentationManager=nil;self.hostView=nil;self.container=nil;
 self.keyboardTargetRegion=nil;self.keyboardOverlay=nil;self.keyboardOppositeEnabled=NO;
 self.desiredFrame=CGRectZero;self.committedFrame=CGRectZero;
 if(completion)completion(NO,@"分屏启动已取消");
}
- (void)dealloc {
 UIView *cover=_resumeCover;if(cover){if(NSThread.isMainThread)[cover removeFromSuperview];else dispatch_async(dispatch_get_main_queue(),^{[cover removeFromSuperview];});}
  id<PVR5Scene> observed=_observedScene;PVR529ActivityObserver *observer=_activityObserver;observer.owner=nil;
  if(observed&&observer){
   void (^removeObserver)(void)=^{@try{[observed removeObserver:observer];}@catch(NSException *exception){}};
   if(NSThread.isMainThread)removeObserver();else dispatch_async(dispatch_get_main_queue(),removeObserver);
  }
 [_watchdog invalidate];
 id<PVR5Scene> scene=_scene;id<PVR5Settings> original=_original;
 NSDictionary *insets=_originalInsets;id<PVR5Presenter> presenter=_presenter;UIView *view=_hostView;
 if(!scene&&!presenter)return;
 id proxy=_keyboardProxyManager,machine=_keyboardProxyMachine,previous=_previousKeyboardPresenter;
 if(NSThread.isMainThread){PVRestoreKeyboardProxy(proxy,machine,scene,presenter,previous);PVReleaseLease(scene,original,insets,presenter,view);}
 else {id manager=_presentationManager;dispatch_async(dispatch_get_main_queue(),^{(void)manager;PVRestoreKeyboardProxy(proxy,machine,scene,presenter,previous);PVReleaseLease(scene,original,insets,presenter,view);});}
}
@end

@implementation PVR529ActivityObserver
- (void)scene:(id)scene didCompleteUpdateWithContext:(id)context error:(NSError *)error {
 // Even main-thread FrontBoard completions must leave the observer stack first.
 __weak typeof(self) weakObserver=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) observer=weakObserver;if(!observer)return;
  PVSplitSession *owner=observer.owner;
  if(owner&&owner.activityObserver==observer)[owner scene:scene didCompleteUpdateWithContext:context error:error];
 });
}
- (void)scene:(id)scene didApplyUpdateWithContext:(id)context {
 if(!NSThread.isMainThread){
  __weak typeof(self) weakObserver=self;
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) observer=weakObserver;if(!observer)return;
   PVSplitSession *owner=observer.owner;
   if(owner&&owner.activityObserver==observer)[owner scene:scene didApplyUpdateWithContext:nil];
  });return;
 }
 PVSplitSession *owner=self.owner;
 if(owner&&owner.activityObserver==self)[owner scene:scene didApplyUpdateWithContext:context];
}
@end
