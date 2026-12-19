#import "PVHomeLaunchCoordinator.h"
#import "PVSplitController.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#include <string.h>
#include <math.h>

typedef NS_ENUM(NSInteger, PVR534Foreground) {
 PVR534ForegroundUnknown, PVR534ForegroundHome, PVR534ForegroundApp
};
typedef NS_ENUM(NSInteger, PVR534SelectionPhase) {
 PVR534SelectionIdle, PVR534SelectionReturningHome, PVR534SelectionWaitingForApp
};
// Private calls are read-only except the single native Home request below.
// Validate argument count and return ABI before any objc_msgSend cast.
static const char *PVR534Type(const char *type) {
 while(type&&*type&&strchr("rnNoORV",*type))type++;
 return type?:"";
}
static NSMethodSignature *PVR534Signature(id object,NSString *name,NSUInteger arguments) {
 SEL sel=NSSelectorFromString(name);
 if(!object||![object respondsToSelector:sel])return nil;
 NSMethodSignature *sig=[object methodSignatureForSelector:sel];
 return sig.numberOfArguments==arguments?sig:nil;
}
static BOOL PVR534Object(id object,NSString *name,id __autoreleasing *result) {
 NSMethodSignature *sig=PVR534Signature(object,name,2);
 if(!sig||PVR534Type(sig.methodReturnType)[0]!='@'||sig.methodReturnLength!=sizeof(id))return NO;
 *result=((id(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name));return YES;
}
static BOOL PVR534Bool(id object,NSString *name,BOOL *result) {
 NSMethodSignature *sig=PVR534Signature(object,name,2);const char *type=PVR534Type(sig.methodReturnType);
 if(!sig||(*type!='B'&&*type!='c')||sig.methodReturnLength!=sizeof(BOOL))return NO;
 *result=((BOOL(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name));return YES;
}
static id PVR534Shared(NSString *name) {
 id result=nil;PVR534Object(NSClassFromString(name),@"sharedInstance",&result);return result;
}
static BOOL PVR534ApplicationBundle(NSString *bundle) {
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return NO;
 return ![@[@"com.apple.springboard",@"com.apple.PreBoard",@"com.apple.backboardd",@"com.apple.purplebuddy",@"com.apple.SplashBoard",@"com.apple.InCallService"] containsObject:bundle];
}
// Use the same unique bundle-to-scene policy as PVSplitSession. In particular a
// cold B must have a real foreground scene before the unchanged attachment runs.
static BOOL PVR534InspectScene(NSString *bundle,BOOL foreground,BOOL *background) {
 id manager=PVR534Shared(@"FBSceneManager");
 NSMethodSignature *sig=PVR534Signature(manager,@"enumerateScenesWithBlock:",3);
 if(!sig||strcmp(PVR534Type(sig.methodReturnType),"v")||strcmp(PVR534Type([sig getArgumentTypeAtIndex:2]),"@?"))return NO;
 NSMutableArray *matches=[NSMutableArray new];
 void (^visit)(id)=^(id scene){
  id process=nil,identity=nil,app=nil,identifier=nil;
  PVR534Object(scene,@"clientProcess",&process);PVR534Object(process,@"identity",&identity);
  PVR534Object(process,@"bundleIdentifier",&app);
  if(!app)PVR534Object(identity,@"embeddedApplicationIdentifier",&app);
  PVR534Object(scene,@"identifier",&identifier);
  BOOL exact=[app isKindOfClass:NSString.class]&&[app isEqualToString:bundle];
  if(!app&&[identifier isKindOfClass:NSString.class])exact=[identifier hasPrefix:[NSString stringWithFormat:@"sceneID:%@-",bundle]]||[identifier isEqualToString:bundle];
  if(exact&&![matches containsObject:scene])[matches addObject:scene];
 };
 ((void(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"enumerateScenesWithBlock:"),visit);
 if(matches.count!=1)return NO;
 id settings=nil;PVR534Object(matches.firstObject,@"settings",&settings);
 if(!settings)return NO;
 NSMethodSignature *frameSig=PVR534Signature(settings,@"frame",2);
 if(!frameSig||strcmp(PVR534Type(frameSig.methodReturnType),@encode(CGRect))||frameSig.methodReturnLength!=sizeof(CGRect))return NO;
 CGRect frame=CGRectZero;NSInvocation *invocation=[NSInvocation invocationWithMethodSignature:frameSig];
 invocation.target=settings;invocation.selector=NSSelectorFromString(@"frame");[invocation invoke];[invocation getReturnValue:&frame];
 if(!isfinite(frame.origin.x)||!isfinite(frame.origin.y)||!isfinite(frame.size.width)||!isfinite(frame.size.height)||frame.size.width<=0||frame.size.height<=0)return NO;
 BOOL active=NO;if(!PVR534Bool(settings,@"isForeground",&active))return NO;
 if(background)*background=!active;
 if(!foreground)return YES;
 if(!active)return NO;
 NSMethodSignature *reasons=PVR534Signature(settings,@"deactivationReasons",2);
 if(!reasons||strcmp(PVR534Type(reasons.methodReturnType),@encode(NSUInteger))||reasons.methodReturnLength!=sizeof(NSUInteger))return NO;
 return ((NSUInteger(*)(id,SEL))objc_msgSend)(settings,NSSelectorFromString(@"deactivationReasons"))==0;
}

static BOOL PVR534SceneReady(NSString *bundle,BOOL foreground) {return PVR534InspectScene(bundle,foreground,NULL);}
static BOOL PVR534SceneBackground(NSString *bundle) {BOOL background=NO;return PVR534InspectScene(bundle,NO,&background)&&background;}
// Positive Home evidence is required in addition to a successful nil-frontmost
// reading; a missing selector or an unrecognised object never means Home.
static BOOL PVR534SwitcherVisible(void) {
 id switcher=PVR534Shared(@"SBMainSwitcherViewController"),ui=PVR534Shared(@"SBUIController");BOOL visible=NO;
 for(NSString *name in @[@"isMainSwitcherVisible",@"isVisible"])
  if(PVR534Bool(switcher,name,&visible)&&visible)return YES;
 return PVR534Bool(ui,@"isAppSwitcherShowing",&visible)&&visible;
}
static BOOL PVR534HomeVisible(void) {
 if(PVR534SwitcherVisible())return NO;
 Class home=NSClassFromString(@"SBHomeScreenWindow");if(!home)return NO;
 Class accessory=NSClassFromString(@"SBAccessoryWindowScene"),curtain=NSClassFromString(@"SBSystemApertureCurtainWindowScene");
 for(UIScene *candidate in UIApplication.sharedApplication.connectedScenes){
  if(![candidate isKindOfClass:UIWindowScene.class])continue;
  UIWindowScene *scene=(UIWindowScene *)candidate;
  if(scene.screen!=UIScreen.mainScreen||scene.activationState!=UISceneActivationStateForegroundActive)continue;
  if((accessory&&[scene isKindOfClass:accessory])||(curtain&&[scene isKindOfClass:curtain]))continue;
  BOOL primary=NO;if(PVR534Bool(scene,@"isMainDisplayWindowScene",&primary)&&!primary)continue;
  for(UIWindow *window in scene.windows){
   if(![window isKindOfClass:home]||window.hidden||window.alpha<0.99||window.windowScene!=scene)continue;
   UIView *root=window.rootViewController.viewIfLoaded;
   if(root&&root.window==window&&!root.hidden&&root.alpha>=0.99&&CGRectGetWidth(window.bounds)>0&&CGRectGetHeight(window.bounds)>0)return YES;
  }
 }
 return NO;
}
static PVR534Foreground PVR534ReadForeground(NSString *__autoreleasing *bundle) {
 *bundle=nil;id application=nil;
 if(!PVR534Object(UIApplication.sharedApplication,@"_accessibilityFrontMostApplication",&application))return PVR534ForegroundUnknown;
 if(!application)return PVR534HomeVisible()?PVR534ForegroundHome:PVR534ForegroundUnknown;
 id identifier=nil;
 if(!PVR534Object(application,@"bundleIdentifier",&identifier)||![identifier isKindOfClass:NSString.class])return PVR534ForegroundUnknown;
 if([identifier isEqualToString:@"com.apple.springboard"])return PVR534HomeVisible()?PVR534ForegroundHome:PVR534ForegroundUnknown;
 if(!PVR534ApplicationBundle(identifier))return PVR534ForegroundUnknown;
 *bundle=identifier;return PVR534ForegroundApp;
}
// R5.35: modern SpringBoard handles Home for a particular SBWindowScene.
// Never send an overlay/accessory/curtain scene or infer main display from order.
static BOOL PVR535MainSceneCandidate(id candidate,BOOL authoritative) {
 Class native=NSClassFromString(@"SBWindowScene");
 if(!native||![candidate isKindOfClass:native]||![candidate isKindOfClass:UIWindowScene.class])return NO;
 UIWindowScene *scene=(UIWindowScene *)candidate;
 if(![UIApplication.sharedApplication.connectedScenes containsObject:scene]||scene.screen!=UIScreen.mainScreen)return NO;
 if(scene.activationState!=UISceneActivationStateForegroundActive&&scene.activationState!=UISceneActivationStateForegroundInactive)return NO;
 for(NSString *name in @[@"SBAccessoryWindowScene",@"SBSystemApertureCurtainWindowScene"]){
  Class excluded=NSClassFromString(name);if(excluded&&[scene isKindOfClass:excluded])return NO;
 }
 BOOL primary=NO;
 if([scene respondsToSelector:NSSelectorFromString(@"isMainDisplayWindowScene")])return PVR534Bool(scene,@"isMainDisplayWindowScene",&primary)&&primary;
 return authoritative;
}
static UIWindowScene *PVR535MainWindowScene(id ui) {
 id nativeMain=nil;PVR534Object(PVR534Shared(@"SBMainWorkspace"),@"mainWindowScene",&nativeMain);
 if(PVR535MainSceneCandidate(nativeMain,YES))return nativeMain;
 id uiScene=nil;PVR534Object(ui,@"windowScene",&uiScene);
 if(PVR535MainSceneCandidate(uiScene,NO))return uiScene;
 NSMutableArray *matches=[NSMutableArray new];
 for(UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
  if(PVR535MainSceneCandidate(candidate,NO))[matches addObject:candidate];
 return matches.count==1?matches.firstObject:nil;
}
static BOOL PVR535SceneHomeABI(NSMethodSignature *sig,BOOL withSourceType) {
 if(!sig||sig.numberOfArguments!=(withSourceType?4:3))return NO;
 const char *type=PVR534Type(sig.methodReturnType),*argument=PVR534Type([sig getArgumentTypeAtIndex:2]);
 if((*type!='B'&&*type!='c')||sig.methodReturnLength!=sizeof(BOOL)||argument[0]!='@'||argument[1]=='?')return NO;
 if(!withSourceType)return YES;
 const char *sourceType=PVR534Type([sig getArgumentTypeAtIndex:3]);
 return strcmp(sourceType,@encode(NSUInteger))==0&&sizeof(NSUInteger)==sizeof(void *);
}
static id PVR534HomeTarget(SEL *selector,BOOL *returnsBool,UIWindowScene *__autoreleasing *windowScene,BOOL *withSourceType) {
 *selector=NULL;*returnsBool=NO;*windowScene=nil;*withSourceType=NO;
 id ui=PVR534Shared(@"SBUIController");
 NSString *sceneSelector=@"handleHomeButtonSinglePressUpForWindowScene:",*sourceSelector=@"handleHomeButtonSinglePressUpForWindowScene:withSourceType:";
 SEL sceneSEL=NSSelectorFromString(sceneSelector),sourceSEL=NSSelectorFromString(sourceSelector);
 // A present scene-aware entry owns the route. Invalid ABI or missing verified
 // primary scene must fail closed; never bypass scene validation via global Home.
 if([ui respondsToSelector:sceneSEL]){
  NSMethodSignature *sig=PVR534Signature(ui,sceneSelector,3);
  if(!PVR535SceneHomeABI(sig,NO))return nil;
  UIWindowScene *main=PVR535MainWindowScene(ui);if(!main)return nil;
  *selector=sceneSEL;*returnsBool=YES;*windowScene=main;return ui;
 }
 if([ui respondsToSelector:sourceSEL]){
  NSMethodSignature *sig=PVR534Signature(ui,sourceSelector,4);
  if(!PVR535SceneHomeABI(sig,YES))return nil;
  UIWindowScene *main=PVR535MainWindowScene(ui);if(!main)return nil;
  *selector=sourceSEL;*returnsBool=YES;*windowScene=main;*withSourceType=YES;return ui;
 }
 // Legacy routes are only considered when no scene-aware entry exists.
 id springboard=UIApplication.sharedApplication;
 NSMethodSignature *sig=PVR534Signature(springboard,@"_simulateHomeButtonPress",2);
 if(sig&&strcmp(PVR534Type(sig.methodReturnType),"v")==0&&sig.methodReturnLength==0){
  *selector=NSSelectorFromString(@"_simulateHomeButtonPress");*returnsBool=NO;return springboard;
 }
 sig=PVR534Signature(ui,@"handleHomeButtonSinglePressUp",2);
 const char *type=PVR534Type(sig.methodReturnType);
 if(sig&&(*type=='B'||*type=='c')&&sig.methodReturnLength==sizeof(BOOL)){
  *selector=NSSelectorFromString(@"handleHomeButtonSinglePressUp");*returnsBool=YES;return ui;
 }
 PVLog([NSString stringWithFormat:@"r535-home-unavailable ui=%@ sceneABI=%d sourceABI=%d mainScene=%@",NSStringFromClass([ui class]),PVR535SceneHomeABI(PVR534Signature(ui,sceneSelector,3),NO),PVR535SceneHomeABI(PVR534Signature(ui,sourceSelector,4),YES),NSStringFromClass([PVR535MainWindowScene(ui) class])]);
 return nil;
}
static BOOL PVR534CanRequestHome(void) {SEL selector=NULL;BOOL returnsBool=NO,withSourceType=NO;UIWindowScene *scene=nil;return PVR534HomeTarget(&selector,&returnsBool,&scene,&withSourceType)!=nil;}
static BOOL PVR534RequestHome(void) {
 SEL selector=NULL;BOOL returnsBool=NO,withSourceType=NO;UIWindowScene *scene=nil;
 id target=PVR534HomeTarget(&selector,&returnsBool,&scene,&withSourceType);if(!target)return NO;
 PVLog([NSString stringWithFormat:@"r535-home-route selector=%@ scene=%@",NSStringFromSelector(selector),scene?NSStringFromClass(scene.class):@"legacy-global"]);
 // Exactly one dispatch per tap. A BOOL success is not Home confirmation: the
 // unchanged poll still waits for a visible Home AND App A background evidence.
 if(scene&&withSourceType)return ((BOOL(*)(id,SEL,id,NSUInteger))objc_msgSend)(target,selector,scene,(NSUInteger)0);
 if(scene)return ((BOOL(*)(id,SEL,id))objc_msgSend)(target,selector,scene);
 if(returnsBool)return ((BOOL(*)(id,SEL))objc_msgSend)(target,selector);
 ((void(*)(id,SEL))objc_msgSend)(target,selector);return YES;
}

@interface PVHomeLaunchCoordinator ()
@property(nonatomic,readwrite,getter=isArmed) BOOL armed;
@property(nonatomic) PVR534SelectionPhase phase;
@property(nonatomic) NSUInteger epoch;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic,copy) NSString *firstBundleID;
@property(nonatomic,copy) NSSet<NSString *> *allowedReturnForegroundBundles;
@property(nonatomic) BOOL keepingExplicitBundle;
@property(nonatomic) BOOL keptHomeRequested;
@property(nonatomic,copy) NSString *candidateBundleID;
@property(nonatomic) NSUInteger candidateReads;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,copy) void (^selection)(NSString *,NSString *);
@property(nonatomic,copy) void (^status)(NSString *,BOOL);
- (void)poll;
- (void)reset;
- (void)finishWithMessage:(NSString *)message;
@end

@implementation PVHomeLaunchCoordinator
- (void)reset {
 self.epoch++;[self.timer invalidate];self.timer=nil;self.armed=NO;self.phase=PVR534SelectionIdle;
 self.firstBundleID=nil;self.candidateBundleID=nil;self.candidateReads=0;self.deadline=0;
 self.allowedReturnForegroundBundles=nil;self.keepingExplicitBundle=NO;self.keptHomeRequested=NO;
 self.selection=nil;self.status=nil;
}
- (void)cancel {
 NSAssert(NSThread.isMainThread,@"Launch cancellation is main-thread only");
 BOOL armed=self.isArmed;void (^status)(NSString *,BOOL)=self.status;
 [self reset];if(armed){PVLog(@"r534-selection-cancelled");if(status)status(@"",NO);}
}
- (void)finishWithMessage:(NSString *)message {
 void (^status)(NSString *,BOOL)=self.status;[self reset];
 PVLog([@"r534-selection-ended:" stringByAppendingString:message?:@""]);if(status)status(message?:@"",NO);
}
- (void)beginWithSelection:(void (^)(NSString *,NSString *))selection status:(void (^)(NSString *,BOOL))status {
 NSAssert(NSThread.isMainThread,@"Launch selection is main-thread only");
 [self cancel];
 @try {
  if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){if(status)status(@"请先关闭系统面板并解锁",NO);return;}
  NSString *first=nil;
  if(PVR534ReadForeground(&first)!=PVR534ForegroundApp){if(status)status(@"请先打开第一个应用，再点悬浮球",NO);return;}
  if(!PVR534CanRequestHome()){if(status)status(@"当前系统未提供兼容的回桌面接口",NO);return;}
  if(!PVR534SceneReady(first,YES)){if(status)status(@"当前应用场景尚未准备好，或存在多个窗口",NO);return;}
  self.firstBundleID=first;self.selection=selection;self.status=status;
  self.armed=YES;self.phase=PVR534SelectionReturningHome;self.deadline=NSProcessInfo.processInfo.systemUptime+8.0;
  NSUInteger epoch=++self.epoch;__weak typeof(self) weakSelf=self;
  self.timer=[NSTimer timerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *timer){[weakSelf poll];}];
  self.timer.tolerance=0.02;[[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
  if(status)status(@"正在挂起当前应用并返回桌面",YES);
  // Leave UIControl's callback before asking the workspace to transition Home.
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) owner=weakSelf;if(!owner||!owner.isArmed||owner.epoch!=epoch)return;
   @try {
    NSString *current=nil;
    if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||PVR534ReadForeground(&current)!=PVR534ForegroundApp||![current isEqualToString:owner.firstBundleID]){
     [owner finishWithMessage:@"应用或系统界面已改变，已取消本次分屏选择"];return;
    }
    if(!PVR534RequestHome()){[owner finishWithMessage:@"系统未接受回桌面请求"];return;}
    PVLog([NSString stringWithFormat:@"r534-home-requested A=%@ epoch=%lu",owner.firstBundleID,(unsigned long)epoch]);
   }@catch(NSException *exception){[owner finishWithMessage:[@"回桌面接口异常：" stringByAppendingString:exception.name]];}
  });
 }@catch(NSException *exception){
  [self reset];PVLog([@"r534-selection-exception:" stringByAppendingString:exception.name]);if(status)status(@"系统场景暂不可读，请稍后重试",NO);
 }
}
- (void)beginKeepingBundleID:(NSString *)bundleID
 allowedForegroundBundleIDs:(NSArray<NSString *> *)allowedBundleIDs
                  selection:(void (^)(NSString *,NSString *))selection
                     status:(void (^)(NSString *,BOOL))status {
 NSAssert(NSThread.isMainThread,@"Explicit Home selection is main-thread only");
 [self cancel];
 @try {
  NSSet *allowed=[NSSet setWithArray:allowedBundleIDs?:@[]];
  if(!PVR534ApplicationBundle(bundleID)||!allowed.count||![allowed containsObject:bundleID]){
   if(status)status(@"保留应用信息无效，未启动分屏选择",NO);return;
  }
  if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){
   if(status)status(@"请先关闭系统面板并解锁",NO);return;
  }
  NSString *front=nil;PVR534Foreground state=PVR534ReadForeground(&front);
  if(state==PVR534ForegroundApp&&![allowed containsObject:front]){
   if(status)status(@"前台应用已变化，取消重新选择",NO);return;
  }
  self.firstBundleID=[bundleID copy];self.allowedReturnForegroundBundles=allowed;
  self.keepingExplicitBundle=YES;self.keptHomeRequested=NO;
  self.selection=selection;self.status=status;self.armed=YES;
  BOOL atHome=state==PVR534ForegroundHome&&PVR534SceneBackground(bundleID);
  self.phase=atHome?PVR534SelectionWaitingForApp:PVR534SelectionReturningHome;
  NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
  self.deadline=now+(atHome?120.0:8.0);
  self.epoch++;__weak typeof(self) weakSelf=self;
  self.timer=[NSTimer timerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *timer){[weakSelf poll];}];
  self.timer.tolerance=0.02;[[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
  PVLog([NSString stringWithFormat:@"r537-reselect-armed keep=%@ foreground=%@ state=%ld homeRequest=0",bundleID,front?:@"",(long)state]);
  if(atHome){
   if(status)status(@"已确认回到桌面；保留应用已挂起，点击另一个应用即可分屏",YES);
   return;
  }
  if(status)status(@"正在确认桌面状态；将保留当前上屏应用，等待手动打开另一个应用",YES);
  // Poll after this call returns. poll's exception boundary, interruption fence
  // and bounded deadline cover every Home request; no second async path.

 }@catch(NSException *exception){
  [self reset];PVLog([@"r537-reselect-exception:" stringByAppendingString:exception.name]);
  if(status)status(@"系统场景暂不可读，已取消重新选择",NO);
 }
}
- (void)poll {
 if(!self.isArmed)return;
 @try {
  if(PVSystemDeviceLocked()){[self finishWithMessage:@"锁屏已取消本次分屏选择"];return;}
  NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
  if(now>=self.deadline){[self finishWithMessage:self.phase==PVR534SelectionReturningHome?@"未确认返回桌面，已取消":@"选择已超时，请在第一个应用里重新点悬浮球"];return;}
  if(PVSystemSplitInterruptionActive()||PVR534SwitcherVisible()){[self finishWithMessage:@"系统面板或切换器已取消本次分屏选择，请在应用里重新点球"];return;}
  NSString *second=nil;PVR534Foreground state=PVR534ReadForeground(&second);
  if(state==PVR534ForegroundHome){
   if(!PVR534SceneBackground(self.firstBundleID)){self.candidateBundleID=nil;self.candidateReads=0;return;}
   if(self.phase==PVR534SelectionReturningHome){
    self.phase=PVR534SelectionWaitingForApp;self.deadline=now+120.0;
    PVLog(@"r534-home-confirmed-wait-user-app-launch");if(self.status)self.status(@"已挂起第一个应用，点击另一个应用即可分屏\n再点悬浮球可取消",YES);
   }
   self.candidateBundleID=nil;self.candidateReads=0;return;
  }
  if(self.keepingExplicitBundle&&self.phase==PVR534SelectionReturningHome){
   if(state==PVR534ForegroundUnknown){self.candidateBundleID=nil;self.candidateReads=0;return;}
   if(state==PVR534ForegroundApp){
    if(![self.allowedReturnForegroundBundles containsObject:second]){
     [self finishWithMessage:@"前台已切换到无关应用，取消重新选择"];return;
    }
    if(!self.keptHomeRequested){
     if(!PVR534CanRequestHome()){
      [self finishWithMessage:@"当前系统未提供兼容的回桌面接口"];return;
     }
     NSString *current=nil;
     if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||PVR534ReadForeground(&current)!=PVR534ForegroundApp||![self.allowedReturnForegroundBundles containsObject:current])return;
     self.keptHomeRequested=YES;
     if(!PVR534RequestHome()){
      [self finishWithMessage:@"系统未接受回桌面请求"];return;
     }
     PVLog([NSString stringWithFormat:@"r537-home-requested-once keep=%@ foreground=%@ epoch=%lu",self.firstBundleID,current,(unsigned long)self.epoch]);
    }
    self.candidateBundleID=nil;self.candidateReads=0;return;
   }
  }
  // An unknown reading, or B before a positively observed Home, is NOT selection.
  if(self.phase!=PVR534SelectionWaitingForApp||state!=PVR534ForegroundApp){self.candidateBundleID=nil;self.candidateReads=0;return;}
  if([second isEqualToString:self.firstBundleID]){
   if(![self.candidateBundleID isEqualToString:second]&&self.status)self.status(@"请选择与第一个应用不同的应用",YES);
   self.candidateBundleID=second;self.candidateReads=0;return;
  }
  if(![self.candidateBundleID isEqualToString:second]){self.candidateBundleID=second;self.candidateReads=1;return;}
  if(++self.candidateReads<2)return;
  if(!PVR534SceneReady(self.firstBundleID,NO)||!PVR534SceneReady(second,YES))return;
  NSString *current=nil;
  if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||PVR534ReadForeground(&current)!=PVR534ForegroundApp||![current isEqualToString:second])return;
  NSString *first=[self.firstBundleID copy],*chosen=[second copy];
  void (^selection)(NSString *,NSString *)=self.selection;void (^status)(NSString *,BOOL)=self.status;
  // Consume and invalidate polling BEFORE calling into FrontBoard attachment.
  [self reset];if(status)status(@"",NO);
  PVLog([NSString stringWithFormat:@"r534-one-shot-consumed A=%@ B=%@",first,chosen]);
  if(selection)selection(first,chosen);
 }@catch(NSException *exception){[self finishWithMessage:[@"场景检测异常：" stringByAppendingString:exception.name]];}
}
- (void)dealloc {[self.timer invalidate];}
@end
