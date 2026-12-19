#import "PVSplitController.h"
#import "PVAppCatalog.h"
#import "PVHomeLaunchCoordinator.h"
#import "PVSplitSession.h"
#import "PVSceneKeeper.h"
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

// R5.60: enforce actual monotonic spacing, independent of display-link FPS hooks.
static BOOL PVR560DividerTickDue(CFTimeInterval now,CFTimeInterval notBefore) {
 return isfinite(now)&&isfinite(notBefore)&&now>=notBefore;
}

// R5.59: the run loop may retain the link, never its controller.
@interface PVR559DividerFrameTarget : NSObject
@property(nonatomic,weak) PVSplitController *owner;
- (void)tick:(CADisplayLink *)link;
@end

@interface PVRegionView : UIView
@property(nonatomic,copy) void (^onTouch)(void);
@end
@implementation PVRegionView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
 UIView *hit=[super hitTest:point withEvent:event];
 // R5.16: hit-testing must never move focus. The keyboard renders in a plain layer
 // container, so a keyboard tap in one pane used to steal focus for the other.
 if(hit && event.type==UIEventTypeTouches && self.onTouch)self.onTouch();
 return hit;
}
@end

// R5.45: draw the divider-colored corner cutouts ABOVE both remote scene hosts.
// A sibling cover cannot be replaced by a presenter's own opaque black backing.
@interface PVPaneCornerCover : UIView
@property(nonatomic,strong) CAShapeLayer *paneMask;
@property(nonatomic) CGRect previousBounds;
@property(nonatomic) CGFloat previousRadius;
- (void)updateForRegion:(UIView *)region fill:(UIColor *)fill split:(BOOL)split;
@end
@implementation PVPaneCornerCover
+ (Class)layerClass { return CAShapeLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
 if((self=[super initWithFrame:frame])){
  self.userInteractionEnabled=NO;self.isAccessibilityElement=NO;self.opaque=NO;
  self.backgroundColor=UIColor.clearColor;self.previousBounds=CGRectNull;self.previousRadius=-1;
  self.paneMask=[CAShapeLayer layer];self.paneMask.fillColor=UIColor.blackColor.CGColor;
  ((CAShapeLayer *)self.layer).fillRule=kCAFillRuleEvenOdd;
 }
 return self;
}
- (void)updateForRegion:(UIView *)region fill:(UIColor *)fill split:(BOOL)split {
 CGRect bounds=region.bounds;
 CGFloat radius=split?MIN(20.0,MAX(0.0,MIN(CGRectGetWidth(bounds),CGRectGetHeight(bounds))*0.5)):0.0;
 [CATransaction begin];[CATransaction setDisableActions:YES];
 self.frame=region.frame;self.hidden=region.hidden||!split;
 ((CAShapeLayer *)self.layer).fillColor=fill.CGColor;
 if(region.layer.mask!=self.paneMask)region.layer.mask=self.paneMask;
 region.layer.cornerRadius=radius;region.layer.cornerCurve=kCACornerCurveContinuous;
 if(!CGRectEqualToRect(bounds,self.previousBounds)||radius!=self.previousRadius){
  // The EXACT same four-corner path clips the pane and cuts the cover's hole.
  UIBezierPath *outline=[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius];
  self.paneMask.frame=bounds;self.paneMask.path=outline.CGPath;
  UIBezierPath *cutouts=[UIBezierPath bezierPathWithRect:bounds];[cutouts appendPath:outline];
  ((CAShapeLayer *)self.layer).path=cutouts.CGPath;
  self.previousBounds=bounds;self.previousRadius=radius;
 }
 [CATransaction commit];
}
@end

// A keyboard host must never fall through PVRegionView's focus-changing hitTest.
// Empty overlay space is transparent to touches; native child hit-testing stays intact.
@interface PVKeyboardOverlayView : UIView
@end
@implementation PVKeyboardOverlayView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
 UIView *hit=[super hitTest:point withEvent:event];return hit==self?nil:hit;
}
@end

@interface PVSplitController ()
@property(nonatomic,strong) PVHomeLaunchCoordinator *homeLaunch;
// r602：原生手势入口模式，悬浮球永久不出现。
@property(nonatomic) BOOL nativeEntryOnly;
- (void)pv_showLauncher;
- (void)pv_hideLauncher;
@property(nonatomic,strong) UILabel *launchHint;
@property(nonatomic) NSUInteger launchHintSerial;
@property(nonatomic) CGPoint launcherNormalizedPosition;
@property(nonatomic) BOOL launcherPositionLoaded;
@property(nonatomic) NSUInteger launcherFadeSerial;
@property(nonatomic) BOOL launcherDragging;
- (void)launcherTapped;
- (void)beginHomeSelection;
- (void)invalidateMenuAction;
- (BOOL)isCurrentMenuAction:(NSUInteger)serial generation:(NSUInteger)generation;
- (void)performMenuActionAfterDismissal:(UIAlertController *)menu serial:(NSUInteger)serial generation:(NSUInteger)generation completion:(void (^)(void))completion;
- (void)reselectApplicationsFromSplitFromMenu:(UIAlertController *)menu;
- (void)exitSplitAndOpenFirstApplicationFromMenu:(UIAlertController *)menu;
- (void)showLaunchHint:(NSString *)message;
- (void)positionLauncher;
- (void)saveLauncherPosition;
- (void)cancelLauncherFade;
- (void)scheduleLauncherFade;
- (void)launcherInteractionBegan:(UIButton *)button;
- (void)launcherInteractionEnded:(UIButton *)button;
- (void)dragLauncher:(UIPanGestureRecognizer *)gesture;
@property(nonatomic,strong) PVKeyboardOverlayView *keyboardOverlay;
@property(nonatomic) BOOL keyboardSuspended;
@property(nonatomic,strong) UIView *configuration;
@property(nonatomic,strong) UIStackView *settings;
@property(nonatomic,strong) UIView *split;
@property(nonatomic,strong) PVRegionView *regionA;
@property(nonatomic,strong) PVRegionView *regionB;
@property(nonatomic,strong) PVPaneCornerCover *cornerCoverA;
@property(nonatomic,strong) PVPaneCornerCover *cornerCoverB;
- (void)updatePaneCorners;
@property(nonatomic,strong) UIView *divider;
@property(nonatomic,strong) UIView *grip;
@property(nonatomic,strong) UIButton *launcher;
@property(nonatomic,strong) UIButton *pickA;
@property(nonatomic,strong) UIButton *pickB;
@property(nonatomic,strong) UIButton *startButton;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,copy) NSArray<NSString *> *bundleIDs;
@property(nonatomic,copy) NSArray<NSString *> *names;
@property(nonatomic,strong) PVSplitSession *sessionA;
@property(nonatomic,strong) PVSplitSession *sessionB;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL starting;
@property(nonatomic) BOOL initialStartAbortRequested;
@property(nonatomic) BOOL swapped;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger menuActionSerial;
@property(nonatomic) CGFloat ratio;
@property(nonatomic,strong) CADisplayLink *dividerDisplayLink;
@property(nonatomic,weak) PVSplitSession *dividerSessionA;
@property(nonatomic,weak) PVSplitSession *dividerSessionB;
@property(nonatomic) NSUInteger dividerDragSerial;
@property(nonatomic) NSUInteger dividerDragGeneration;
@property(nonatomic) BOOL dividerDragActive;
@property(nonatomic) BOOL dividerDragDirty;
@property(nonatomic) CGFloat pendingDragRatio;
@property(nonatomic,weak) UIWindow *dividerDragWindow;
@property(nonatomic) CGRect dividerDragBounds;
@property(nonatomic) CGRect dividerDragViewBounds;
@property(nonatomic) UIInterfaceOrientation dividerDragOrientation;
@property(nonatomic) NSUInteger dividerInputSamples;
@property(nonatomic) NSUInteger dividerAppliedTicks;
@property(nonatomic) CFTimeInterval dividerStartedAt;
@property(nonatomic) double dividerMaximumTickMs;
@property(nonatomic) CFTimeInterval dividerNextApplyAt;
@property(nonatomic) CFTimeInterval dividerLastApplyAt;
@property(nonatomic) double dividerMinimumApplyIntervalMs;
@property(nonatomic) NSUInteger dividerRateLimitedTicks;
@property(nonatomic) CFTimeInterval layoutDiagnosticStamp;
- (void)cancelDividerDrag;
- (void)dividerFrameTick:(CADisplayLink *)link;
- (BOOL)dividerDragValidForSerial:(NSUInteger)serial;
- (BOOL)applyPendingDividerRatioForSerial:(NSUInteger)serial final:(BOOL)final;
@property(nonatomic) NSInteger focusedRegion;
@property(nonatomic) NSUInteger orientationRequestSerial;
@property(nonatomic) NSUInteger orientationRequestAttempts;
@property(nonatomic) NSTimeInterval orientationRequestStamp;
@property(nonatomic) UIInterfaceOrientationMask requestedInterfaceMask;
@property(nonatomic,weak) UIWindow<PVWindowOrientationHost> *orientationOwningWindow;
@property(nonatomic) BOOL orientationRequestApplying;
@property(nonatomic) BOOL orientationOverrideActive;
@property(nonatomic) NSUInteger swapCoverSerial;
@property(nonatomic) CFTimeInterval swapCoverStartedAt;
@property(nonatomic,strong) UIView *swapCoverA;
@property(nonatomic,strong) UIView *swapCoverB;
@property(nonatomic) CGSize lastSize;
@property(nonatomic) CGRect keyboardScreenFrame;
@property(nonatomic) BOOL keyboardFrameValid;
@property(nonatomic) CGFloat keyboardOcclusion;
@property(nonatomic) UIInterfaceOrientation lastOrientation;
@property(nonatomic,copy) NSNotification *lastKeyboardNotification;
@property(nonatomic,strong) NSTimer *keyboardPollTimer;
@property(nonatomic,strong) NSTimer *systemInterruptionTimer;
@property(nonatomic) BOOL systemInterruptionPending;
@property(nonatomic) BOOL systemOverlaySuspended;
@property(nonatomic) BOOL suspendedByHome;
@property(nonatomic) BOOL systemResumeInProgress;
@property(nonatomic) BOOL bubbleResumePresentationStaged;
@property(nonatomic) NSUInteger bubbleResumePresentationSerial;
@property(nonatomic,strong) NSArray<UIColor *> *bubbleResumeBackgrounds;
@property(nonatomic,strong) NSArray<NSNumber *> *bubbleResumeOpaqueFlags;
@property(nonatomic) BOOL bubbleResumeInteractionEnabled;
@property(nonatomic) NSUInteger nativeUnknownReads;
@property(nonatomic) NSTimeInterval systemInterruptionStarted;
@property(nonatomic) NSTimeInterval keyboardEventDiagnosticStamp;
@property(nonatomic) BOOL keyboardDown;
@property(nonatomic) NSInteger keyboardConfirmationNeeded;
@property(nonatomic) NSInteger keyboardConfirmationSeen;
// R5.11: keyboard up -> the focused app fills the screen; keyboard down -> split restored.
@property(nonatomic) BOOL keyboardCollapsePending;
@property(nonatomic) NSUInteger keyboardCollapseSerial;
@property(nonatomic) NSTimeInterval keyboardModeSettlingUntil;
// R5.57: show evidence is not permission to resize a scene mid-animation.
@property(nonatomic) NSTimeInterval keyboardShowSettlingUntil;
@property(nonatomic) BOOL keyboardVisibleTerminal;
@property(nonatomic) NSUInteger keyboardVisibleScreenSamples;
@property(nonatomic) BOOL keyboardPromotionPending;
@property(nonatomic) NSUInteger keyboardPromotionSerial;
// R5.60: terminal is monotonic within an input episode; later Will cannot undo it.
@property(nonatomic) BOOL keyboardEarlyAttemptConsumed;
@property(nonatomic) BOOL keyboardEarlyTerminalSeen;
- (BOOL)enqueueEarlyKeyboardPromotionForNotification:(NSNotification *)notification;
- (void)cancelKeyboardPromotion;
- (void)deferKeyboardPromotion;
@property(nonatomic) BOOL keyboardFullScreen;
@property(nonatomic) NSInteger keyboardFullScreenPane;
@property(nonatomic) BOOL keyboardFullScreenLandscape;
@property(nonatomic) NSUInteger keyboardViewportTransitionSerial;
@property(nonatomic) NSTimeInterval rotationActivityGraceUntil;
@property(nonatomic) NSUInteger rotationActivityGraceSerial;
// Atomic scalar epoch: odd while rotating; only main thread mutates it.
@property(atomic) NSUInteger keyboardEventEpoch;
@property(nonatomic) BOOL keyboardViewportTransitioning;
@property(nonatomic) BOOL keyboardPromotionSuppressedUntilHide;
@property(nonatomic) CGFloat ratioBeforeKeyboard;
- (void)trackKeyboardPresence:(NSNotification *)notification;
- (void)deferKeyboardCollapse;
- (void)keyboardCollapseTimeout;
- (void)cancelKeyboardCollapse;
- (void)relayoutAfterKeyboard;
- (void)focusRegion:(NSInteger)region;
- (void)adoptKeyboardRegion;
- (void)promoteFullScreen;
- (void)restoreSplit;
- (void)resetKeyboardPromotionForRotation;
- (void)rearmKeyboardPromotionIfPhysicallyHidden;
- (void)stopKeyboardPoll;
- (void)scheduleKeyboardPoll;
- (void)systemInterruptionTick:(NSTimer *)timer;
- (void)sceneInterrupted:(NSString *)message;
- (void)cancelInitialPairStartForGeneration:(NSUInteger)generation message:(NSString *)message;
- (void)confirmInitialPairStartForGeneration:(NSUInteger)generation attempt:(NSUInteger)attempt stableReads:(NSUInteger)stableReads;
- (void)pausePairForSystemEvent:(NSString *)message;
- (void)minimizePairToLauncher;
- (void)resumePairFromLauncher;
- (void)stageBubbleResumeForGeneration:(NSUInteger)generation completion:(void (^)(void))completion;
- (void)finishBubbleResumePresentation:(BOOL)success;
- (void)finishPairResume:(BOOL)success message:(NSString *)message generation:(NSUInteger)generation home:(BOOL)home;
- (void)resumePairAfterTransientOverlay;
- (void)evaluateNativeSystemInterruption;
- (void)deviceOrientationChanged:(NSNotification *)notification;
- (void)requestLandscapeGeometryIfNeeded:(NSString *)reason;
- (void)restoreNaturalGeometryIfNeeded:(NSString *)reason;
- (void)requestPhysicalGeometryMask:(UIInterfaceOrientationMask)mask reason:(NSString *)reason;
- (void)releaseOrientationGeometryForReason:(NSString *)reason;
- (void)invalidateSupportedOrientationPolicy;
- (void)clearSwapCovers;
- (void)stageSwapCoversForRegionA:(CGRect)frameA regionB:(CGRect)frameB serial:(NSUInteger)serial;
- (void)settleSwapCoversForSerial:(NSUInteger)serial attempt:(NSUInteger)attempt;
- (void)animateSwapCoversToFinalFramesForSerial:(NSUInteger)serial;
@end

@implementation PVR559DividerFrameTarget
- (void)tick:(CADisplayLink *)link {
 PVSplitController *owner=self.owner;
 if(!owner){[link invalidate];return;}
 [owner dividerFrameTick:link];
}
@end

// R5.20: UIKit keyboard notifications lied on device (empty frames while keys were up,
// hide notices with stale rectangles). Ask the window server instead through the
// SCREEN service that SpringBoard hosts. Objective-C protocols are declared elsewhere,
// so every message here goes through the runtime by selector name.
// SCREENServerPort lives in SpringBoard, so it is resolved at runtime through the
// symbol table instead of a link-time reference.
#include <dlfcn.h>
#include <string.h>
typedef void *(*PVScreenServerPortFunction)(void);
static void *PVScreenServerPort(void) {
 static void *address;
 static BOOL resolved;
 if (!resolved) {
  resolved = YES;
  address = dlsym(RTLD_DEFAULT, "SCREENServerPort");
  if (!address) address = dlsym(RTLD_DEFAULT, "_SCREENServerPort");
  if (!address) PVLog(@"r521-screen-port-symbol-missing");
 }
 return address;
}
static void *PVScreenServiceHandle(void) {
 static void *service;
 static BOOL attempted;
 if (attempted) return service;
 attempted = YES;
 @try {
  PVScreenServerPortFunction portFunction = (PVScreenServerPortFunction)PVScreenServerPort();
  if (!portFunction) return NULL;
  void *port = portFunction();
  Class cls = NSClassFromString(@"SCREENServer");
  if (!port || !cls) return NULL;
  SEL selector = NSSelectorFromString(@"initWithPort:");
  if (![cls instancesRespondToSelector:selector]) return NULL;
  NSMethodSignature *signature = [cls instanceMethodSignatureForSelector:selector];
  NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
  id target = [cls alloc];
  invocation.target = target;
  invocation.selector = selector;
  [invocation setArgument:&port atIndex:2];
  [invocation invoke];
  id result = nil;
  [invocation getReturnValue:&result];
  if (result) service = (__bridge_retained void *)result;
 } @catch (NSException *exception) {
  service = NULL;
 }
 return service;
}
// R5.23: inspect the ABI before copying a private selector's return value.
static BOOL PVReadScreenBounds(id object,SEL selector,CGRect *box) {
 NSMethodSignature *signature=[object methodSignatureForSelector:selector];
 if(!signature||signature.numberOfArguments!=2)return NO;
 const char *type=signature.methodReturnType;
 while(*type&&strchr("rnNoORV",*type))type++;
 NSInvocation *invocation=[NSInvocation invocationWithMethodSignature:signature];
 invocation.target=object;invocation.selector=selector;
 if(strcmp(type,@encode(CGRect))==0&&signature.methodReturnLength==sizeof(CGRect)){
  [invocation invoke];[invocation getReturnValue:box];
 }else if(type[0]=='@'&&signature.methodReturnLength==sizeof(id)){
  __unsafe_unretained id value=nil;[invocation invoke];[invocation getReturnValue:&value];
  if(![value isKindOfClass:NSValue.class]||strcmp([value objCType],@encode(CGRect))!=0)return NO;
  *box=[value CGRectValue];
 }else return NO;
 return isfinite(box->origin.x)&&isfinite(box->origin.y)&&isfinite(box->size.width)&&isfinite(box->size.height)&&box->size.width>0&&box->size.height>0;
}
static BOOL PVReadScreenLayer(id object,SEL selector,CGFloat *value) {
 NSMethodSignature *signature=[object methodSignatureForSelector:selector];
 if(!signature||signature.numberOfArguments!=2)return NO;
 const char *type=signature.methodReturnType;
 while(*type&&strchr("rnNoORV",*type))type++;
 union {signed char c;unsigned char C;short s;unsigned short S;int i;unsigned int I;long l;unsigned long L;long long q;unsigned long long Q;float f;double d;BOOL B;} result={0};
 if(!*type||!strchr("cCsSiIlLqQfdB",*type)||signature.methodReturnLength>sizeof(result))return NO;
 NSInvocation *invocation=[NSInvocation invocationWithMethodSignature:signature];
 invocation.target=object;invocation.selector=selector;[invocation invoke];[invocation getReturnValue:&result];
 switch(*type){
  case 'c':*value=result.c;break;case 'C':*value=result.C;break;case 's':*value=result.s;break;case 'S':*value=result.S;break;
  case 'i':*value=result.i;break;case 'I':*value=result.I;break;case 'l':*value=result.l;break;case 'L':*value=result.L;break;
  case 'q':*value=result.q;break;case 'Q':*value=result.Q;break;case 'f':*value=result.f;break;case 'd':*value=result.d;break;case 'B':*value=result.B;break;
  default:return NO;
 }
 return isfinite(*value);
}
static CGFloat PVWindowServerKeyboardHeight(void) {
 void *handle = PVScreenServiceHandle();
 if (!handle) return -1;
 id service = (__bridge id)handle;
 static SEL allWindowsSelector;
 if (!allWindowsSelector) allWindowsSelector = NSSelectorFromString(@"allWindows");
 if (![service respondsToSelector:allWindowsSelector]) return -1;
 NSArray *windows = nil;
 @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
  windows = [service performSelector:allWindowsSelector];
#pragma clang diagnostic pop
 } @catch (NSException *exception) {
  return -1;
 }
 if (![windows isKindOfClass:NSArray.class]) return -1;
 static SEL layerSelector, boundsSelector, ownerSelector;
 if (!layerSelector) {
  layerSelector = NSSelectorFromString(@"layer");
  boundsSelector = NSSelectorFromString(@"bounds");
  ownerSelector = NSSelectorFromString(@"windowOwnerName");
 }
 CGFloat height = 0;
 NSUInteger decoded=0,unreadable=0;
 CGFloat screenH = UIScreen.mainScreen.bounds.size.height;
 @try {
  for (id window in windows) {
   if (![window respondsToSelector:boundsSelector]){unreadable++;continue;}
   CGRect box = CGRectZero;
   if(!PVReadScreenBounds(window,boundsSelector,&box)){unreadable++;continue;}
   decoded++;
   CGFloat wid = CGRectGetWidth(box), wheight = CGRectGetHeight(box);
   if (wid < 200 || wheight < 60 || wheight > screenH * 0.6) continue;
   CGFloat layer = 0;
   if(![window respondsToSelector:layerSelector]||!PVReadScreenLayer(window,layerSelector,&layer)){unreadable++;continue;}
   BOOL named = NO;
   if ([window respondsToSelector:ownerSelector]) {
    id owner = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    owner = [window performSelector:ownerSelector];
#pragma clang diagnostic pop
    if ([owner isKindOfClass:NSString.class]) named = [(NSString *)owner rangeOfString:@"Keyboard" options:NSCaseInsensitiveSearch].location != NSNotFound;
   }
   if (named && layer >= 100) { if (wheight > height) height = wheight; continue; }
   if (layer >= 2000 && wheight >= 150) { if (wheight > height) height = wheight; }
  }
 } @catch (NSException *exception) {
  PVLog([@"r523-screen-probe-exception " stringByAppendingString:exception.name]);
  return -1;
 }
 if(height<=0&&((windows.count>0&&decoded==0)||unreadable>0))return -1;
 return height;
}
static CGRect PVKeyboardEndFrame(NSNotification *notification) {
 id value = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
 return [value isKindOfClass:NSValue.class] ? [value CGRectValue] : CGRectZero;
}
// R5.19: keys are on screen when any keyboard notification carries a non-empty
// rectangle, hide notification or not. An empty rectangle is the only "down" evidence.
static BOOL PVKeyboardGeometryShown(NSNotification *notification) {
 return PVKeyboardEndFrame(notification).size.height > 40;
}

static NSString * const PVLauncherPositionXKey=@"com.82flex.pvprototype.launcher.x";
static NSString * const PVLauncherPositionYKey=@"com.82flex.pvprototype.launcher.y";
@implementation PVSplitController
- (CGRect)launcherCenterBounds {
 CGRect bounds=self.view.bounds;UIEdgeInsets safe=self.view.safeAreaInsets;
 CGFloat halfW=CGRectGetWidth(self.launcher.bounds)*0.5,halfH=CGRectGetHeight(self.launcher.bounds)*0.5,pad=8;
 CGFloat minX=MAX(halfW,safe.left+halfW+pad),maxX=MIN(CGRectGetWidth(bounds)-halfW,CGRectGetWidth(bounds)-safe.right-halfW-pad);
 CGFloat minY=MAX(halfH,safe.top+halfH+pad),maxY=MIN(CGRectGetHeight(bounds)-halfH,CGRectGetHeight(bounds)-safe.bottom-halfH-pad);
 if(maxX<minX)minX=maxX=CGRectGetMidX(bounds);
 if(maxY<minY)minY=maxY=CGRectGetMidY(bounds);
 return CGRectMake(minX,minY,MAX(0,maxX-minX),MAX(0,maxY-minY));
}
- (void)loadLauncherPositionIfNeeded {
 if(self.launcherPositionLoaded)return;
 self.launcherPositionLoaded=YES;NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
 id x=[defaults objectForKey:PVLauncherPositionXKey],y=[defaults objectForKey:PVLauncherPositionYKey];
 double nx=[x isKindOfClass:NSNumber.class]?[x doubleValue]:NAN,ny=[y isKindOfClass:NSNumber.class]?[y doubleValue]:NAN;
 self.launcherNormalizedPosition=(isfinite(nx)&&isfinite(ny))?CGPointMake(MIN(1,MAX(0,nx)),MIN(1,MAX(0,ny))):CGPointMake(0.96,0.58);
}
- (void)saveLauncherPosition {
 if(!self.launcher)return;
 CGRect area=[self launcherCenterBounds];CGPoint center=self.launcher.center;
 CGFloat nx=area.size.width>0?(center.x-area.origin.x)/area.size.width:0.5;
 CGFloat ny=area.size.height>0?(center.y-area.origin.y)/area.size.height:0.5;
 self.launcherNormalizedPosition=CGPointMake(MIN(1,MAX(0,nx)),MIN(1,MAX(0,ny)));
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
 [defaults setDouble:self.launcherNormalizedPosition.x forKey:PVLauncherPositionXKey];
 [defaults setDouble:self.launcherNormalizedPosition.y forKey:PVLauncherPositionYKey];
}
- (void)positionLauncher {
 if(!self.launcher)return;
 [self loadLauncherPositionIfNeeded];self.launcher.bounds=CGRectMake(0,0,44,44);
 CGRect area=[self launcherCenterBounds];
 self.launcher.center=CGPointMake(area.origin.x+self.launcherNormalizedPosition.x*area.size.width,
                                 area.origin.y+self.launcherNormalizedPosition.y*area.size.height);
}
// r621：这两个方法此前只在类扩展里声明、从未实现，任何 stopPair/startPair 调用都抛
// `-[PVSplitController pv_showLauncher]: unrecognized selector`，把分屏启动整条链打断。
// 原生手势入口模式下悬浮球必须永久不出现（r603 约束），这里只是兜底恢复可见。
- (void)pv_showLauncher {
 if(!self.launcher)return;
 if(self.nativeEntryOnly){self.launcher.hidden=YES;self.launcher.alpha=0;self.launcher.userInteractionEnabled=NO;return;}
 self.launcher.hidden=NO;self.launcher.userInteractionEnabled=YES;self.launcher.alpha=1.0;
 [self positionLauncher];
 if(self.launcher.superview==self.view)[self.view bringSubviewToFront:self.launcher];
 [self scheduleLauncherFade];
 PVLog(@"r621-launcher-shown nativeEntryOnly=0");
}
- (void)pv_hideLauncher {
 if(!self.launcher)return;
 [self cancelLauncherFade];
 self.launcher.hidden=YES;self.launcher.alpha=0;self.launcher.userInteractionEnabled=NO;
}
// R5.36: serial cancellation prevents old idle callbacks from fading a new interaction.
- (void)cancelLauncherFade {self.launcherFadeSerial++;[self.launcher.layer removeAllAnimations];}
- (void)scheduleLauncherFade {
 [self cancelLauncherFade];NSUInteger serial=self.launcherFadeSerial;UIButton *button=self.launcher;
 if(!button||button.hidden||self.launcherDragging)return;
 button.alpha=1.0;__weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  if(!owner||owner.launcherFadeSerial!=serial||owner.launcher.hidden||owner.launcherDragging||owner.launcher.tracking)return;
  [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{owner.launcher.alpha=0.28;} completion:nil];
 });
}
- (void)launcherInteractionBegan:(UIButton *)button {
 [self cancelLauncherFade];button.alpha=1.0;
}
- (void)launcherInteractionEnded:(UIButton *)button {
 if(!button.hidden)[self scheduleLauncherFade];
}
- (void)dragLauncher:(UIPanGestureRecognizer *)gesture {
 UIGestureRecognizerState state=gesture.state;
 if(state==UIGestureRecognizerStateBegan){self.launcherDragging=YES;[self cancelLauncherFade];self.launcher.alpha=1.0;}
 if(state==UIGestureRecognizerStateChanged||state==UIGestureRecognizerStateBegan||state==UIGestureRecognizerStateEnded){
  // Translate from the grab point; never snap the ball's center to the finger.
  CGPoint delta=[gesture translationInView:self.view],center=self.launcher.center;CGRect area=[self launcherCenterBounds];
  center=CGPointMake(MIN(CGRectGetMaxX(area),MAX(CGRectGetMinX(area),center.x+delta.x)),
                     MIN(CGRectGetMaxY(area),MAX(CGRectGetMinY(area),center.y+delta.y)));
  self.launcher.center=center;[gesture setTranslation:CGPointZero inView:self.view];
  self.launcherNormalizedPosition=CGPointMake(area.size.width>0?(center.x-area.origin.x)/area.size.width:0.5,
                                             area.size.height>0?(center.y-area.origin.y)/area.size.height:0.5);
 }
 if(state==UIGestureRecognizerStateEnded||state==UIGestureRecognizerStateCancelled||state==UIGestureRecognizerStateFailed){
  self.launcherDragging=NO;[self saveLauncherPosition];[self scheduleLauncherFade];
 }
}
- (UIButton *)button:(NSString *)title action:(SEL)selector {
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
 [button setTitle:title forState:UIControlStateNormal];
 button.titleLabel.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
 [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
 [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
 return button;
}
- (void)viewDidLoad {
 [super viewDidLoad];
 self.view.backgroundColor=UIColor.clearColor;
 self.bundleIDs=@[@"com.apple.mobilesafari",@"com.apple.mobilenotes"];
 self.names=@[@"Safari",@"备忘录"];self.ratio=0.5;self.focusedRegion=-1;
 [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(deviceOrientationChanged:) name:UIDeviceOrientationDidChangeNotification object:UIDevice.currentDevice];
 self.configuration=[UIView new];self.configuration.backgroundColor=UIColor.systemBackgroundColor;
 self.configuration.hidden=YES;[self.view addSubview:self.configuration];
 UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;
 [self.configuration addSubview:scroll];
 self.settings=[UIStackView new];self.settings.axis=UILayoutConstraintAxisVertical;self.settings.spacing=18;
 self.settings.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:self.settings];
 UILayoutGuide *safe=self.configuration.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[
  [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
  [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
  [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
  [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
  [self.settings.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
  [self.settings.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
  [self.settings.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
  [self.settings.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
  [self.settings.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]
 ]];
 UILabel *title=[UILabel new];title.text=@"PV · 屏幕分区";title.font=[UIFont systemFontOfSize:27 weight:UIFontWeightBold];
 UILabel *intro=[UILabel new];intro.numberOfLines=0;intro.text=@"竖屏上下，横屏左右。启动后只保留两块应用区域与中间分隔条；点击分隔条操作，拖动调整比例。";
 self.pickA=[self button:@"" action:@selector(chooseA)];self.pickB=[self button:@"" action:@selector(chooseB)];
 UIButton *prepareA=[self button:@"先全屏打开第一个应用" action:@selector(prepareA)];
 UIButton *prepareB=[self button:@"先全屏打开第二个应用" action:@selector(prepareB)];
 self.startButton=[self button:@"开始分屏" action:@selector(startPair)];
 UIButton *close=[self button:@"返回" action:@selector(closePanel)];
 self.status=[UILabel new];self.status.numberOfLines=0;self.status.font=[UIFont systemFontOfSize:14];
 self.status.textColor=UIColor.secondaryLabelColor;
 self.status.text=@"R5 候选版：需先打开两个应用创建场景。接口不兼容会退出并恢复，不回退到缩略图或悬浮窗口。";
 for(UIView *v in @[title,intro,self.pickA,self.pickB,prepareA,prepareB,self.startButton,self.status,close])[self.settings addArrangedSubview:v];
 self.split=[UIView new];self.split.backgroundColor=UIColor.darkGrayColor;self.split.hidden=YES;
 [self.view addSubview:self.split];self.regionA=[PVRegionView new];self.regionB=[PVRegionView new];
 for(UIView *region in @[self.regionA,self.regionB]){region.clipsToBounds=YES;region.layer.cornerRadius=20.0;region.layer.cornerCurve=kCACornerCurveContinuous;region.backgroundColor=UIColor.clearColor;[self.split addSubview:region];}
 self.regionA.tag=0;self.regionB.tag=1;
 for(UIView *region in @[self.regionA,self.regionB]){
  UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(regionTapped:)];
  tap.cancelsTouchesInView=NO;
  [region addGestureRecognizer:tap];
 }
 self.divider=[UIView new];self.divider.backgroundColor=UIColor.darkGrayColor;self.divider.userInteractionEnabled=YES;
 self.divider.isAccessibilityElement=YES;self.divider.accessibilityLabel=@"分屏分隔条，点击显示操作，拖动调整比例";
 [self.divider addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragDivider:)]];
 [self.divider addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showSplitMenu)]];
 self.grip=[UIView new];self.grip.backgroundColor=UIColor.lightGrayColor;self.grip.layer.cornerRadius=2;
 [self.divider addSubview:self.grip];
 self.keyboardOverlay=[PVKeyboardOverlayView new];self.keyboardOverlay.clipsToBounds=YES;
 self.keyboardOverlay.backgroundColor=UIColor.clearColor;self.keyboardOverlay.hidden=YES;
 [self.split addSubview:self.keyboardOverlay];
 self.cornerCoverA=[[PVPaneCornerCover alloc] initWithFrame:CGRectZero];self.cornerCoverB=[[PVPaneCornerCover alloc] initWithFrame:CGRectZero];
 [self.split addSubview:self.cornerCoverA];[self.split addSubview:self.cornerCoverB];[self.split addSubview:self.divider];
 self.launcher=[self button:@"⚽️" action:@selector(launcherTapped)];self.launcher.backgroundColor=UIColor.secondarySystemBackgroundColor;
 self.launcher.titleLabel.font=[UIFont systemFontOfSize:25 weight:UIFontWeightSemibold];
 self.homeLaunch=[PVHomeLaunchCoordinator new];
 self.launcher.layer.cornerRadius=22;self.launcher.accessibilityLabel=@"将当前应用挂起，回桌面选择另一个应用分屏";
 [self.launcher addTarget:self action:@selector(launcherInteractionBegan:) forControlEvents:UIControlEventTouchDown];
 [self.launcher addTarget:self action:@selector(launcherInteractionEnded:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
 UIPanGestureRecognizer *launcherPan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragLauncher:)];
 launcherPan.cancelsTouchesInView=YES;launcherPan.maximumNumberOfTouches=1;[self.launcher addGestureRecognizer:launcherPan];
 [self.view addSubview:self.launcher];[self scheduleLauncherFade];
 NSNotificationCenter *notifications=NSNotificationCenter.defaultCenter;
 for(NSString *name in @[UIKeyboardWillShowNotification,UIKeyboardWillChangeFrameNotification,UIKeyboardDidChangeFrameNotification,UIKeyboardWillHideNotification,UIKeyboardDidHideNotification,UIKeyboardDidShowNotification])
  [notifications addObserver:self selector:@selector(keyboardFrameChanged:) name:name object:nil];
 self.split.clipsToBounds=YES;
 [self updateChoices];PVLog(@"r545-pane-corners loaded both=1 fill=divider.backgroundColor radius=20");PVLog(@"r52-controller-ready-fixed-viewport-proxy-candidate");
}
- (void)dealloc {
 [_dividerDisplayLink invalidate];
 [NSNotificationCenter.defaultCenter removeObserver:self];
 [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
 [_swapCoverA removeFromSuperview];[_swapCoverB removeFromSuperview];
}
- (void)keyboardFrameChanged:(NSNotification *)notification {
 if(!NSThread.isMainThread){
  NSUInteger epoch=self.keyboardEventEpoch;if(epoch&1)return;
  dispatch_async(dispatch_get_main_queue(),^{
   if(self.keyboardEventEpoch!=epoch)return;
   [self keyboardFrameChanged:notification];
  });return;
 }
 if(!self.active||self.systemOverlaySuspended||self.suspendedByHome||self.keyboardViewportTransitioning)return;
 BOOL hiding=[notification.name isEqualToString:UIKeyboardWillHideNotification]||[notification.name isEqualToString:UIKeyboardDidHideNotification];
 NSValue *value=notification.userInfo[UIKeyboardFrameEndUserInfoKey];
 self.keyboardFrameValid=!hiding&&[value isKindOfClass:NSValue.class];
 self.keyboardScreenFrame=self.keyboardFrameValid?value.CGRectValue:CGRectZero;
 // R5.7: shrink only the focused pane to the keyboard's top edge. The unfocused
 // pane and split geometry are untouched, so no desktop strip can be uncovered.
 // R5.10: keyboard frames proved unreliable on device (R5.9); log only, never resize.
 self.keyboardConfirmationSeen++;
 self.lastKeyboardNotification = notification;
 [self trackKeyboardPresence:notification];
 // R5.33: evidence/geometry above is never throttled; only formatted diagnostics.
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(now-self.keyboardEventDiagnosticStamp>=1.0){
 self.keyboardEventDiagnosticStamp=now;
 PVLog([NSString stringWithFormat:@"r533-keyboard-state down=%d fullscreen=%d pane=%ld need=%ld seen=%ld",
       self.keyboardDown,self.keyboardFullScreen,(long)self.keyboardFullScreenPane,(long)self.keyboardConfirmationNeeded,(long)self.keyboardConfirmationSeen]);
 // R5.24: notifications update evidence; only a mode/owner change requests layout.
 PVLog([NSString stringWithFormat:@"r52-keyboard-event %@ screenFrame=%@ focused=%ld view=%@ split=%@",notification.name,NSStringFromCGRect(self.keyboardScreenFrame),(long)self.focusedRegion,NSStringFromCGRect(self.view.bounds),NSStringFromCGRect(self.split.frame)]);
 [self.sessionA logKeyboardState:notification.name];
 [self.sessionB logKeyboardState:notification.name];
 }
}
// R5.7: only the focused pane yields space to the native keyboard. Region frames,
// the divider and the split viewport stay as laid out; a deduction is reported to
// the focused scene as a bottom safe-area inset so its content lifts off the keys.
- (void)applyKeyboardOcclusion {
 CGFloat occlusion=0;
 CGRect keyFrame=self.keyboardScreenFrame;BOOL usable=self.keyboardFrameValid&&self.active&&!self.starting&&!self.keyboardSuspended&&self.focusedRegion>=0;
 if(usable&&CGRectGetWidth(self.split.bounds)<=CGRectGetHeight(self.split.bounds)&&!self.view.window.hidden){
  // Keyboard notifications may be posted in screen space, which can be rotated.
  UIInterfaceOrientation orientation=[self viewportOrientation];
  if(orientation==UIInterfaceOrientationLandscapeLeft||orientation==UIInterfaceOrientationLandscapeRight)keyFrame=CGRectMake(0,0,0,0);
  UIWindow *window=self.view.window;
  if(window){
   CGRect top=[window convertRect:keyFrame fromWindow:nil];
   // Only the part sitting below the split's bottom edge covers content.
   CGFloat covered=CGRectGetMaxY(self.split.bounds)-CGRectGetMinY(top);
   CGFloat limit=CGRectGetHeight(self.split.bounds)*0.8;
   if(covered>1)occlusion=MIN(covered,MAX(0,limit));
  }
 }
 if(fabs(occlusion-self.keyboardOcclusion)<0.5)return;
 PVLog([NSString stringWithFormat:@"r57-keyboard-occlusion %.1f focused=%ld keyFrame=%@",(double)occlusion,(long)self.focusedRegion,NSStringFromCGRect(self.keyboardScreenFrame)]);
 self.keyboardOcclusion=occlusion;
 [self.view setNeedsLayout];
 [self.view layoutIfNeeded];
}
- (void)updateChoices {
 [self.pickA setTitle:[@"第一区域：" stringByAppendingString:self.names[0]] forState:UIControlStateNormal];
 [self.pickB setTitle:[@"第二区域：" stringByAppendingString:self.names[1]] forState:UIControlStateNormal];
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
 if(self.active&&!self.suspendedByHome&&!self.systemOverlaySuspended&&!self.systemInterruptionPending&&self.requestedInterfaceMask)return self.requestedInterfaceMask;
 return [super supportedInterfaceOrientations];
}
- (void)invalidateSupportedOrientationPolicy {
 SEL selector=NSSelectorFromString(@"setNeedsUpdateOfSupportedInterfaceOrientations");
 if([self respondsToSelector:selector])((void(*)(id,SEL))objc_msgSend)(self,selector);
}
- (void)deviceOrientationChanged:(NSNotification *)notification {
 if(!NSThread.isMainThread){__weak typeof(self) weakSelf=self;dispatch_async(dispatch_get_main_queue(),^{[weakSelf deviceOrientationChanged:notification];});return;}
 UIDeviceOrientation device=UIDevice.currentDevice.orientation;
 PVLog([NSString stringWithFormat:@"r557-device-orientation device=%ld bounds=%@ scene=%ld",(long)device,NSStringFromCGRect(self.view.bounds),(long)self.view.window.windowScene.interfaceOrientation]);
 if(!self.active||self.starting)return;
 if(device==UIDeviceOrientationLandscapeLeft||device==UIDeviceOrientationLandscapeRight)[self requestLandscapeGeometryIfNeeded:@"device-orientation"];
 else if(device==UIDeviceOrientationPortrait||device==UIDeviceOrientationPortraitUpsideDown)[self restoreNaturalGeometryIfNeeded:@"device-orientation"];
}
- (void)requestLandscapeGeometryIfNeeded:(NSString *)reason {
 UIDeviceOrientation device=UIDevice.currentDevice.orientation;
 if(device!=UIDeviceOrientationLandscapeLeft&&device!=UIDeviceOrientationLandscapeRight)return;
 UIInterfaceOrientationMask mask=device==UIDeviceOrientationLandscapeLeft?UIInterfaceOrientationMaskLandscapeRight:UIInterfaceOrientationMaskLandscapeLeft;
 [self requestPhysicalGeometryMask:mask reason:reason];
}
- (void)restoreNaturalGeometryIfNeeded:(NSString *)reason {
 UIDeviceOrientation device=UIDevice.currentDevice.orientation;
 if(device!=UIDeviceOrientationPortrait&&device!=UIDeviceOrientationPortraitUpsideDown)return;
 [self requestPhysicalGeometryMask:UIInterfaceOrientationMaskPortrait reason:reason];
}
- (void)requestPhysicalGeometryMask:(UIInterfaceOrientationMask)mask reason:(NSString *)reason {
 // R5.57: NEVER request geometry on SBWindowScene. UIKit's own rotation and
 // readback are scoped to PVPairDemoWindow, with no global orientation hook.
 if(!NSThread.isMainThread||self.orientationRequestApplying||!self.active||self.starting||self.suspendedByHome||self.systemOverlaySuspended||self.systemInterruptionPending||self.systemResumeInProgress||self.keyboardViewportTransitioning||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
 UIWindow<PVWindowOrientationHost> *window=(id)self.view.window;
 if(![(id)window conformsToProtocol:@protocol(PVWindowOrientationHost)]||window.hidden||window.rootViewController!=self)return;
 UIWindowScene *scene=window.windowScene;
 if(!scene||scene.activationState==UISceneActivationStateBackground||scene.activationState==UISceneActivationStateUnattached)return;
 UIInterfaceOrientation target=UIInterfaceOrientationUnknown;
 if(mask==UIInterfaceOrientationMaskLandscapeLeft)target=UIInterfaceOrientationLandscapeLeft;
 else if(mask==UIInterfaceOrientationMaskLandscapeRight)target=UIInterfaceOrientationLandscapeRight;
 else if(mask==UIInterfaceOrientationMaskPortrait)target=UIInterfaceOrientationPortrait;
 if(target==UIInterfaceOrientationUnknown)return;
 if(self.orientationOwningWindow&&self.orientationOwningWindow!=window)return;
 if(self.requestedInterfaceMask!=mask){self.requestedInterfaceMask=mask;self.orientationRequestAttempts=0;self.orientationRequestStamp=0;[self invalidateSupportedOrientationPolicy];}
 BOOL landscape=UIInterfaceOrientationIsLandscape(target);
 BOOL boundsMatch=CGRectGetWidth(self.view.bounds)>1&&CGRectGetHeight(self.view.bounds)>1&&CGRectGetWidth(window.bounds)>1&&CGRectGetHeight(window.bounds)>1&&(CGRectGetWidth(self.view.bounds)>CGRectGetHeight(self.view.bounds))==landscape&&(CGRectGetWidth(window.bounds)>CGRectGetHeight(window.bounds))==landscape;
 UIInterfaceOrientation native=[window pv_effectiveInterfaceOrientation];
 if(native==target&&boundsMatch){
  if(self.orientationRequestAttempts)PVLog([NSString stringWithFormat:@"r557-window-native-confirmed native=%ld window=%@ controller=%@ sharedScene=%ld pixel-ready-unverified",(long)native,NSStringFromCGRect(window.bounds),NSStringFromCGRect(self.view.bounds),(long)scene.interfaceOrientation]);
  self.orientationRequestAttempts=0;self.orientationRequestStamp=0;return;
 }
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(self.orientationRequestAttempts>=6||(self.orientationRequestStamp>0&&(now-self.orientationRequestStamp)<0.8))return;
 self.orientationRequestStamp=now;
 NSUInteger attempt=++self.orientationRequestAttempts,serial=++self.orientationRequestSerial,generation=self.generation;
 self.orientationRequestApplying=YES;
 BOOL submitted=NO;
 @try {submitted=[window pv_requestInterfaceOrientation:target];}
 @finally {self.orientationRequestApplying=NO;}
 self.orientationOverrideActive=[window pv_hasOrientationOverride];
 if(self.orientationOverrideActive)self.orientationOwningWindow=window;
 PVLog([NSString stringWithFormat:@"r557-window-orientation-attempt serial=%lu attempt=%lu reason=%@ target=%ld submitted=%d native=%ld window=%@ controller=%@ sharedScene=%ld",(unsigned long)serial,(unsigned long)attempt,reason?:@"unknown",(long)target,submitted,(long)[window pv_effectiveInterfaceOrientation],NSStringFromCGRect(window.bounds),NSStringFromCGRect(self.view.bounds),(long)scene.interfaceOrientation]);
 __weak typeof(self) weakSelf=self;__weak UIWindow<PVWindowOrientationHost> *weakWindow=window;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;UIWindow<PVWindowOrientationHost> *current=weakWindow;
  if(!owner||!current||owner.generation!=generation||owner.orientationRequestSerial!=serial||owner.view.window!=current||!owner.active||owner.suspendedByHome)return;
  BOOL dimensions=CGRectGetWidth(owner.view.bounds)>1&&CGRectGetHeight(owner.view.bounds)>1&&CGRectGetWidth(current.bounds)>1&&CGRectGetHeight(current.bounds)>1&&(CGRectGetWidth(owner.view.bounds)>CGRectGetHeight(owner.view.bounds))==landscape&&(CGRectGetWidth(current.bounds)>CGRectGetHeight(current.bounds))==landscape;
  UIInterfaceOrientation actual=[current pv_effectiveInterfaceOrientation];
  BOOL confirmed=actual==target&&dimensions;
  PVLog([NSString stringWithFormat:@"r557-window-native-readback serial=%lu attempt=%lu target=%ld native=%ld dimensions=%d confirmed=%d scene=%ld pixel-ready-unverified",(unsigned long)serial,(unsigned long)attempt,(long)target,(long)actual,dimensions,confirmed,(long)current.windowScene.interfaceOrientation]);
  if(confirmed){owner.orientationRequestAttempts=0;owner.orientationRequestStamp=0;}
  else if(attempt>=6)PVLog(@"r557-window-native-unresolved-budget-exhausted-not-success");
  [owner.view setNeedsLayout];
 });
}
- (void)releaseOrientationGeometryForReason:(NSString *)reason {
 NSAssert(NSThread.isMainThread,@"Window orientation ownership is main-thread only");
 UIWindow<PVWindowOrientationHost> *window=self.orientationOwningWindow;
 if(!window&&[(id)self.view.window conformsToProtocol:@protocol(PVWindowOrientationHost)])window=(id)self.view.window;
 BOOL policyChanged=self.requestedInterfaceMask!=0;
 self.orientationRequestSerial++;self.orientationRequestAttempts=0;self.orientationRequestStamp=0;self.requestedInterfaceMask=0;
 if(policyChanged)[self invalidateSupportedOrientationPolicy];
 // The window retains the original native orientation across lock/panel pauses.
 if(window&&[window pv_hasOrientationOverride]){
  if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){self.orientationOwningWindow=window;self.orientationOverrideActive=YES;[window pv_restoreInterfaceOrientation];return;}
  [window pv_restoreInterfaceOrientation];
 }
 self.orientationOverrideActive=window&&[window pv_hasOrientationOverride];
 self.orientationOwningWindow=self.orientationOverrideActive?window:nil;
 PVLog([NSString stringWithFormat:@"r557-window-orientation-release reason=%@ pending=%d native=%ld",reason?:@"unknown",self.orientationOverrideActive,(long)[window pv_effectiveInterfaceOrientation]]);
}
- (UIInterfaceOrientation)viewportOrientation {
 // A wide rectangle is not proof of rotation. The hosting WINDOW's native
 // orientation wins even when SpringBoard's shared scene remains portrait.
 UIWindow *window=self.view.window;
 if([(id)window conformsToProtocol:@protocol(PVWindowOrientationHost)]){
  UIInterfaceOrientation native=[(id<PVWindowOrientationHost>)window pv_effectiveInterfaceOrientation];
  // Retain the inherited reconciliation diagnostic on a real native readback,
  // not as a dummy marker. Native state alone still is not a pixel-ready fence.
  if(native!=UIInterfaceOrientationUnknown&&self.lastOrientation!=native)PVLog([NSString stringWithFormat:@"r552-viewport-orientation-reconciled source=native-window scene=%ld bounds=%@ device=%ld resolved=%ld pixel-ready-unverified",(long)window.windowScene.interfaceOrientation,NSStringFromCGRect(self.view.bounds),(long)UIDevice.currentDevice.orientation,(long)native]);
  if(native!=UIInterfaceOrientationUnknown)return native;
 }
 UIInterfaceOrientation scene=window.windowScene.interfaceOrientation;
 return scene!=UIInterfaceOrientationUnknown?scene:UIInterfaceOrientationPortrait;
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];CGRect bounds=self.view.bounds;UIEdgeInsets safe=self.view.safeAreaInsets;
 // r603：布局是最后一道兜底，任何路径把球放回来都在这儿按死。
 if(self.nativeEntryOnly&&self.launcher&&!self.launcher.hidden){self.launcher.hidden=YES;self.launcher.alpha=0;PVLog(@"r603-launcher-hidden-by-layout");}
 if((!self.active||self.suspendedByHome)&&self.orientationOverrideActive)[self releaseOrientationGeometryForReason:@"deferred-system-release"];
 if(self.active&&!CGSizeEqualToSize(self.lastSize,bounds.size)){
  UIWindowScene *scene=self.view.window.windowScene;
  PVLog([NSString stringWithFormat:@"r557-window-layout device=%ld scene=%ld sceneBounds=%@ window=%@ controller=%@",(long)UIDevice.currentDevice.orientation,(long)scene.interfaceOrientation,NSStringFromCGRect(scene.coordinateSpace.bounds),NSStringFromCGRect(self.view.window.bounds),NSStringFromCGRect(bounds)]);
 }
 if(self.active){
  UIDeviceOrientation device=UIDevice.currentDevice.orientation;
  if(device==UIDeviceOrientationLandscapeLeft||device==UIDeviceOrientationLandscapeRight)[self requestLandscapeGeometryIfNeeded:@"layout"];
  else if(device==UIDeviceOrientationPortrait||device==UIDeviceOrientationPortraitUpsideDown)[self restoreNaturalGeometryIfNeeded:@"layout"];
 }
 self.configuration.frame=bounds;self.split.frame=bounds; // Keyboard layers must overlay; never uncover the desktop.
 [self positionLauncher]; // R5.36: relayout/rotation preserves the user's normalized position.
 if(!self.active)return;
 // R5.61: budget BEFORE formatting hot diagnostics; geometry is never sampled.
 CFTimeInterval diagnosticNow=NSProcessInfo.processInfo.systemUptime;
 BOOL emitLayoutDiagnostic=!self.dividerDragActive||self.layoutDiagnosticStamp<=0||diagnosticNow-self.layoutDiagnosticStamp>=0.25;
 if(emitLayoutDiagnostic)self.layoutDiagnosticStamp=diagnosticNow;
 CGFloat width=CGRectGetWidth(self.split.bounds),height=CGRectGetHeight(self.split.bounds),gap=12;
 // Keyboard visibility never changes the physical viewport or split ratio.
 BOOL landscape=CGRectGetWidth(bounds)>CGRectGetHeight(bounds);
 // R5.49: a host-size/orientation change may arrive without a controller callback.
 // Never render an old keyboard-fullscreen decision into the opposite viewport.
 if(self.keyboardFullScreen&&(self.keyboardFullScreenLandscape!=landscape||[self keyboardRequiresStableViewportForPane:self.keyboardFullScreenPane])){
  [self resetKeyboardPromotionForRotation];
  if(!self.keyboardViewportTransitioning){[self rearmKeyboardPromotionIfPhysicallyHidden];[self scheduleKeyboardPoll];}
 }
 CGFloat length=(landscape?width:height)-gap;
 CGFloat first=floor(MAX(1,length)*self.ratio);
 // R5.24: compute the final frames first. Assigning split frames and then full
 // frames in the same pass resizes the hosted app twice, even when nothing changed.
 CGRect frameA,frameB,dividerFrame,gripFrame;
 if(landscape){
  frameA=CGRectMake(0,0,first,height);dividerFrame=CGRectMake(first,0,gap,height);
  frameB=CGRectMake(first+gap,0,MAX(1,width-first-gap),height);
  gripFrame=CGRectMake(4,(height-36)/2,4,36);
 }else{
  frameA=CGRectMake(0,0,width,first);dividerFrame=CGRectMake(0,first,width,gap);
  frameB=CGRectMake(0,first+gap,width,MAX(1,height-first-gap));
  gripFrame=CGRectMake((width-36)/2,4,36,4);
 }
 if(self.swapped){CGRect firstFrame=frameA;frameA=frameB;frameB=firstFrame;}
 BOOL hideA=NO,hideB=NO;
 if(self.keyboardFullScreen){
  UIView *pane=self.keyboardFullScreenPane==0?self.regionA:(self.keyboardFullScreenPane==1?self.regionB:nil);
  if(pane==self.regionA)frameA=CGRectMake(0,0,width,height);
  else if(pane==self.regionB)frameB=CGRectMake(0,0,width,height);
  BOOL keyboardPaneA=PVRegionHostsKeyboard(self.regionA),keyboardPaneB=PVRegionHostsKeyboard(self.regionB);
  if(pane){hideA=(pane!=self.regionA)&&!keyboardPaneA;hideB=(pane!=self.regionB)&&!keyboardPaneB;}
 }
 if(!CGRectEqualToRect(self.regionA.frame,frameA))self.regionA.frame=frameA;
 if(!CGRectEqualToRect(self.regionB.frame,frameB))self.regionB.frame=frameB;
 if(!CGRectEqualToRect(self.divider.frame,dividerFrame))self.divider.frame=dividerFrame;
 if(!CGRectEqualToRect(self.grip.frame,gripFrame))self.grip.frame=gripFrame;
 if(self.regionA.hidden!=hideA)self.regionA.hidden=hideA;
 if(self.regionB.hidden!=hideB)self.regionB.hidden=hideB;
 if(self.divider.hidden!=self.keyboardFullScreen)self.divider.hidden=self.keyboardFullScreen;
 UIInterfaceOrientation orientation=[self viewportOrientation];
 UIEdgeInsets firstInsets=landscape?UIEdgeInsetsMake(safe.top,safe.left,safe.bottom,0):UIEdgeInsetsMake(safe.top,safe.left,0,safe.right);
 UIEdgeInsets secondInsets=landscape?UIEdgeInsetsMake(safe.top,0,safe.bottom,safe.right):UIEdgeInsetsMake(0,safe.left,safe.bottom,safe.right);
 UIEdgeInsets insetA=self.swapped?secondInsets:firstInsets,insetB=self.swapped?firstInsets:secondInsets;
 // R5.12: polling trace; the view hierarchy log proves promotion even if events are missed.
 if(emitLayoutDiagnostic)PVKeyboardDiagTrace(self.keyboardFullScreen,self.keyboardFullScreenPane,self.focusedRegion,self.keyboardScreenFrame,self.regionA.frame,self.regionB.frame);
 if(self.keyboardFullScreen){
  // The promoted pane carries the full safe area of the screen it now fills.
  UIEdgeInsets full=UIEdgeInsetsMake(safe.top,safe.left,safe.bottom,safe.right);
  if(self.keyboardFullScreenPane==0)insetA=full;else insetB=full;
 }
 // R5.7: the focused pane only — unfocused pane keeps its full height.
 CGFloat bottomHidden=landscape?0:MAX(0,self.keyboardOcclusion);
 if(emitLayoutDiagnostic)PVLog([NSString stringWithFormat:@"r513-geometry origin=(%.0f,%.0f) kbdMinY=%.0f screenH=%.0f occlusion=%.0f",
       (double)CGRectGetMinY(self.keyboardScreenFrame),(double)CGRectGetMaxY(self.keyboardScreenFrame),(double)CGRectGetMinY(self.keyboardScreenFrame),
       (double)CGRectGetHeight(self.view.bounds),(double)bottomHidden]);
 if(bottomHidden>0&&self.focusedRegion==0)insetA.bottom+=bottomHidden;
 if(bottomHidden>0&&self.focusedRegion==1)insetB.bottom+=bottomHidden;
 [self.sessionA updateViewportWithOrientation:orientation safeAreaInsets:insetA];
 [self.sessionB updateViewportWithOrientation:orientation safeAreaInsets:insetB];
 [self updateKeyboardTargets];
 if(emitLayoutDiagnostic)PVLog([NSString stringWithFormat:@"r512-layout fullscreen=%d pane=%ld focus=%ld kbdValid=%d kbd=%@ A=%@ B=%@ hiddenA=%d hiddenB=%d ratio=%.2f",
       self.keyboardFullScreen,(long)self.keyboardFullScreenPane,(long)self.focusedRegion,self.keyboardFrameValid,
       NSStringFromCGRect(self.keyboardScreenFrame),NSStringFromCGRect(self.regionA.frame),NSStringFromCGRect(self.regionB.frame),
       self.regionA.hidden,self.regionB.hidden,(double)self.ratio]);
 [self updatePaneCorners];
 self.lastSize=bounds.size;self.lastOrientation=orientation;
}
- (void)updatePaneCorners {
 UIColor *fill=self.divider.backgroundColor?:UIColor.darkGrayColor;
 // During the transparent resume hand-off, keep all added cover pixels hidden.
 BOOL split=self.active&&!self.keyboardFullScreen&&!self.bubbleResumePresentationStaged;
 if(!self.bubbleResumePresentationStaged)self.split.backgroundColor=fill;
 [self.cornerCoverA updateForRegion:self.regionA fill:fill split:split];
 [self.cornerCoverB updateForRegion:self.regionB fill:fill split:split];
}
// R5.16: the live keyboard host sits inside exactly one of our regions; that region is
// the one the keyboard belongs to, so that is the pane to promote - geometry as truth.
static BOOL PVRegionHostsKeyboard(UIView *region) {
 if (!region || region.hidden || !region.window) return NO;
 Class hostClass = NSClassFromString(@"_UIKeyboardLayerHostView");
 if (!hostClass) return NO;
 NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:region];
 NSUInteger budget = 512;
 while (queue.count && budget--) {
  UIView *view = queue.firstObject;
  [queue removeObjectAtIndex:0];
  if (view != region && [view isKindOfClass:hostClass] && !view.hidden) return YES;
  for (UIView *child in view.subviews) [queue addObject:child];
 }
 return NO;
}
- (NSInteger)keyboardOwningRegion {
 if (!self.active || self.starting) return -1;
 if (PVRegionHostsKeyboard(self.regionA)) return 0;
 if (PVRegionHostsKeyboard(self.regionB)) return 1;
 return -1;
}
- (void)adoptKeyboardRegion {
 if (!self.active || self.starting) return;
 NSInteger owner = [self keyboardOwningRegion];
 if (owner < 0 || owner == self.focusedRegion) return;
 NSInteger previous = self.focusedRegion;
 self.focusedRegion = owner;
 if (owner == 0) { [self.sessionB setFocused:NO]; [self.sessionA setFocused:YES]; }
 else { [self.sessionA setFocused:NO]; [self.sessionB setFocused:YES]; }
 PVLog([NSString stringWithFormat:@"r516-keyboard-region focus %ld->%ld", (long)previous, (long)owner]);
 [self updateKeyboardTargets];
}
- (void)regionTapped:(UITapGestureRecognizer *)tap {
 if (tap.state != UIGestureRecognizerStateEnded) return;
 [self focusRegion:tap.view.tag];
 [self adoptKeyboardRegion];
}
- (void)updateKeyboardTargets {
 BOOL portrait=CGRectGetHeight(self.view.bounds)>=CGRectGetWidth(self.view.bounds);
 BOOL enabled=self.active&&!self.starting&&!self.keyboardSuspended&&portrait&&self.focusedRegion>=0;
 // Release the old owner before moving the shared overlay to the opposite pane.
 if(self.focusedRegion==0){
  [self.sessionB setKeyboardOppositeTarget:self.regionA overlay:self.keyboardOverlay active:NO];
  self.keyboardOverlay.frame=self.regionB.frame;
  [self.sessionA setKeyboardOppositeTarget:self.regionB overlay:self.keyboardOverlay active:enabled];
 }else{
  [self.sessionA setKeyboardOppositeTarget:self.regionB overlay:self.keyboardOverlay active:NO];
  self.keyboardOverlay.frame=self.regionA.frame;
  [self.sessionB setKeyboardOppositeTarget:self.regionA overlay:self.keyboardOverlay active:enabled];
 }
 // R5.13: the overlay must never sit on top of the promoted pane or the keyboard.
 self.keyboardOverlay.userInteractionEnabled=NO;self.keyboardOverlay.backgroundColor=UIColor.clearColor;
 self.keyboardOverlay.hidden=!(enabled&&!self.keyboardFullScreen);
}
- (BOOL)isSystemWideKeyboardNotification:(NSNotification *)notification { return !notification.object; }
- (void)trackKeyboardPresence:(NSNotification *)notification {
 if (!self.active || self.starting || self.keyboardViewportTransitioning) return;
 BOOL hiding=[notification.name isEqualToString:UIKeyboardWillHideNotification]||[notification.name isEqualToString:UIKeyboardDidHideNotification];
 CGRect end=PVKeyboardEndFrame(notification),visible=CGRectIntersection(end,UIScreen.mainScreen.bounds);
 BOOL finite=isfinite(end.origin.x)&&isfinite(end.origin.y)&&isfinite(end.size.width)&&isfinite(end.size.height)&&end.size.width>0&&end.size.height>0;
 BOOL shown=finite&&!hiding&&PVKeyboardGeometryShown(notification)&&!CGRectIsNull(visible)&&CGRectGetHeight(visible)>40;
 BOOL terminalVisible=[notification.name isEqualToString:UIKeyboardDidShowNotification]||[notification.name isEqualToString:UIKeyboardDidChangeFrameNotification];
 if(shown){
  if(terminalVisible&&!self.keyboardEarlyTerminalSeen){
   self.keyboardEarlyTerminalSeen=YES;
   PVLog([NSString stringWithFormat:@"r560-keyboard-first-terminal event=%@ uptime=%.6f",notification.name,NSProcessInfo.processInfo.systemUptime]);
  }
  NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
  BOOL preparing=[notification.name isEqualToString:UIKeyboardWillShowNotification]||[notification.name isEqualToString:UIKeyboardWillChangeFrameNotification];
  if(preparing){
   NSNumber *duration=notification.userInfo[UIKeyboardAnimationDurationUserInfoKey];
   NSTimeInterval seconds=[duration isKindOfClass:NSNumber.class]?duration.doubleValue:0.25;
   if(!isfinite(seconds))seconds=0.25;
   self.keyboardShowSettlingUntil=MAX(self.keyboardShowSettlingUntil,now+MIN(2.0,MAX(0.0,seconds))+0.12);
   self.keyboardVisibleTerminal=NO;self.keyboardVisibleScreenSamples=0;
  }else if(terminalVisible){
   self.keyboardVisibleTerminal=YES;
   self.keyboardShowSettlingUntil=MAX(self.keyboardShowSettlingUntil,now+0.12);
  }
  [self cancelKeyboardCollapse];PVSetSplitKeyboardVisible(YES);
  if(!self.keyboardDown)PVLog(@"r524-keyboard-show-notification");
  self.keyboardDown=YES;self.keyboardConfirmationNeeded=1;self.keyboardConfirmationSeen=1;
  // Will only queues an owned early ticket; no scene resize on this stack.
  if(!preparing||![self enqueueEarlyKeyboardPromotionForNotification:notification])[self confirmKeyboardPresence];
 }else if(hiding||(finite&&(CGRectIsNull(visible)||CGRectGetHeight(visible)<=1))){
  self.keyboardVisibleTerminal=NO;self.keyboardVisibleScreenSamples=0;
  [self cancelKeyboardPromotion];
  if(NSProcessInfo.processInfo.systemUptime<self.keyboardModeSettlingUntil)
   PVLog([NSString stringWithFormat:@"r557-keyboard-resize-hide-deferred event=%@",notification.name]);
  // An intermediate WillHide is not terminal absence after our scene resize.
  [self deferKeyboardCollapse];
 }
 [self scheduleKeyboardPoll];
}
// R5.20: the window server is the truth. One poll per second while the split runs.
- (void)scheduleKeyboardPoll {
 if (!self.active || self.starting || self.keyboardViewportTransitioning || self.systemOverlaySuspended || self.suspendedByHome) return;
 if (!self.keyboardPollTimer) {
  self.keyboardPollTimer = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(keyboardPollFired:) userInfo:nil repeats:YES];
  [[NSRunLoop mainRunLoop] addTimer:self.keyboardPollTimer forMode:NSRunLoopCommonModes];
 }
}
- (void)stopKeyboardPoll {
 // Invalidate queued background notifications too; preserve odd rotation parity.
 self.keyboardEventEpoch+=2;
 [self cancelKeyboardPromotion];[self cancelKeyboardCollapse];
 self.lastKeyboardNotification=nil;
 self.keyboardVisibleTerminal=NO;self.keyboardVisibleScreenSamples=0;self.keyboardShowSettlingUntil=0;
 [self.keyboardPollTimer invalidate];
 self.keyboardPollTimer = nil;
}
- (void)cancelKeyboardCollapse {
 self.keyboardCollapsePending=NO;self.keyboardCollapseSerial++;
 [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(keyboardCollapseTimeout) object:nil];
}
- (void)deferKeyboardCollapse {
 if(!self.active||self.starting||self.keyboardViewportTransitioning||self.systemOverlaySuspended||self.suspendedByHome||self.keyboardSuspended||self.systemInterruptionPending||self.systemResumeInProgress)return;
 if(self.keyboardCollapsePending)return;
 if(!self.keyboardDown&&!self.keyboardFullScreen&&!self.keyboardPromotionSuppressedUntilHide)return;
 self.keyboardCollapsePending=YES;
 NSUInteger serial=++self.keyboardCollapseSerial,generation=self.generation,epoch=self.keyboardEventEpoch,transition=self.keyboardViewportTransitionSerial;
 PVSplitSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 NSTimeInterval delay=MAX(0.35,self.keyboardModeSettlingUntil-NSProcessInfo.processInfo.systemUptime);
 PVLog([NSString stringWithFormat:@"r551-keyboard-hide-deferred delay=%.2f serial=%lu",delay,(unsigned long)serial]);
 __weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  if(!owner||!owner.keyboardCollapsePending||owner.keyboardCollapseSerial!=serial||owner.generation!=generation||owner.keyboardEventEpoch!=epoch||owner.keyboardViewportTransitionSerial!=transition||owner.sessionA!=sessionA||owner.sessionB!=sessionB)return;
  [owner keyboardCollapseTimeout];
 });
}
- (void)keyboardCollapseTimeout {
 if(!self.keyboardCollapsePending)return;
 [self cancelKeyboardCollapse];
 if(!self.active||self.starting||self.keyboardViewportTransitioning||self.systemOverlaySuspended||self.suspendedByHome||self.keyboardSuspended||self.systemInterruptionPending||self.systemResumeInProgress)return;
 // The native observer may have queued its pause notice behind this deadline.
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||[self.sessionA nativeSystemActivity]!=PVSplitNativeActivityForegroundActive||[self.sessionB nativeSystemActivity]!=PVSplitNativeActivityForegroundActive)return;
 CGFloat height=PVWindowServerKeyboardHeight();
 if(isfinite(height)&&height>60)return;
 BOOL absent=isfinite(height)&&height>=0&&height<=60;
 if(!absent){
  NSNotification *event=self.lastKeyboardNotification;
  BOOL hiding=[event.name isEqualToString:UIKeyboardWillHideNotification]||[event.name isEqualToString:UIKeyboardDidHideNotification];
  CGRect end=PVKeyboardEndFrame(event),visible=CGRectIntersection(end,UIScreen.mainScreen.bounds);
  BOOL finite=isfinite(end.origin.x)&&isfinite(end.origin.y)&&isfinite(end.size.width)&&isfinite(end.size.height)&&end.size.width>0&&end.size.height>0;
  // Unknown is not absence. A newer visible notice cancels this ticket too.
  if(!hiding&&finite&&!CGRectIsNull(visible)&&CGRectGetHeight(visible)>40)return;
  BOOL hiddenTerminal=[event.name isEqualToString:UIKeyboardDidHideNotification];
  BOOL frameTerminal=[event.name isEqualToString:UIKeyboardDidChangeFrameNotification];
  absent=hiddenTerminal||(frameTerminal&&finite&&(CGRectIsNull(visible)||CGRectGetHeight(visible)<=1));
  if(!absent)PVLog(@"r557-keyboard-hide-unknown-not-terminal");
 }
 if(!absent)return;
 if(NSProcessInfo.processInfo.systemUptime<self.keyboardModeSettlingUntil){[self deferKeyboardCollapse];return;}
 self.keyboardPromotionSuppressedUntilHide=NO;self.keyboardDown=NO;
 self.keyboardEarlyAttemptConsumed=NO;self.keyboardEarlyTerminalSeen=NO;
 self.keyboardConfirmationNeeded=1;self.keyboardConfirmationSeen=1;
 self.keyboardFrameValid=NO;self.keyboardScreenFrame=CGRectZero;self.lastKeyboardNotification=nil;
 PVLog(@"r551-keyboard-hide-confirmed");
 PVSetSplitKeyboardVisible(NO);[self restoreSplit];[self scheduleKeyboardPoll];
}
- (void)applyKeyboardGeometry:(BOOL)down { (void)down; [self keyboardPollFired:nil]; }
- (void)keyboardPollFired:(NSTimer *)timer {
 if (!self.active || self.starting || self.keyboardViewportTransitioning || self.systemOverlaySuspended || self.suspendedByHome) { [self stopKeyboardPoll]; return; }
 UIDeviceOrientation device=UIDevice.currentDevice.orientation;
 if(device==UIDeviceOrientationLandscapeLeft||device==UIDeviceOrientationLandscapeRight)[self requestLandscapeGeometryIfNeeded:@"visible-pair-poll"];
 else if(device==UIDeviceOrientationPortrait||device==UIDeviceOrientationPortraitUpsideDown)[self restoreNaturalGeometryIfNeeded:@"visible-pair-poll"];
 CGFloat height=PVWindowServerKeyboardHeight();
 BOOL known=isfinite(height)&&height>=0,down=known?(height>60):self.keyboardDown;
 if(known&&down)self.keyboardVisibleScreenSamples=MIN((NSUInteger)2,self.keyboardVisibleScreenSamples+1);
 else self.keyboardVisibleScreenSamples=0;
 BOOL absence=known&&!down;
 NSString *source=known?@"screen":@"unknown";
 if(!known){
  NSNotification *event=self.lastKeyboardNotification;
  CGRect frame=PVKeyboardEndFrame(event);
  BOOL finite=isfinite(frame.origin.x)&&isfinite(frame.origin.y)&&isfinite(frame.size.width)&&isfinite(frame.size.height)&&frame.size.width>0&&frame.size.height>0;
  BOOL hiding=[event.name isEqualToString:UIKeyboardWillHideNotification]||[event.name isEqualToString:UIKeyboardDidHideNotification];
  if(hiding){down=NO;absence=YES;source=@"notification-hide";}
  else if(finite){
   CGRect visible=CGRectIntersection(frame,UIScreen.mainScreen.bounds);
   CGFloat h=CGRectIsNull(visible)?0:CGRectGetHeight(visible);
   if(h>40){down=YES;source=@"notification-visible";}
   else if(h<=1){down=NO;absence=YES;source=@"notification-offscreen";}
  }
 }
 PVLog([NSString stringWithFormat:@"r523-keyboard-source %@ height=%.0f down=%d frame=%@",source,(double)height,down,NSStringFromCGRect(self.keyboardScreenFrame)]);
 PVLog([NSString stringWithFormat:@"r520-keyboard-poll height=%.0f down=%d fullscreen=%d",(double)height,down,self.keyboardFullScreen]);
 if(absence){[self deferKeyboardCollapse];return;}
 if(down){
  [self cancelKeyboardCollapse];self.keyboardDown=YES;
  self.keyboardConfirmationNeeded=1;self.keyboardConfirmationSeen=1;
  PVSetSplitKeyboardVisible(YES);[self confirmKeyboardPresence];
 }
 // Keep sampling while active; missing SCREEN/host data is neither show nor hide.
}
- (void)cancelKeyboardPromotion {
 self.keyboardPromotionPending=NO;self.keyboardPromotionSerial++;
}
- (BOOL)enqueueEarlyKeyboardPromotionForNotification:(NSNotification *)notification {
 // Only this app uses the new path. QQ retains its existing promotion policy.
 if(self.keyboardEarlyAttemptConsumed||self.keyboardEarlyTerminalSeen||self.keyboardPromotionPending||self.keyboardFullScreen||!self.keyboardDown||self.dividerDragActive)return NO;
 if(!self.active||self.starting||self.keyboardSuspended||self.keyboardViewportTransitioning||self.systemOverlaySuspended||self.suspendedByHome||self.systemInterruptionPending||self.systemResumeInProgress||self.keyboardPromotionSuppressedUntilHide)return NO;
 BOOL preparing=[notification.name isEqualToString:UIKeyboardWillShowNotification]||[notification.name isEqualToString:UIKeyboardWillChangeFrameNotification];
 NSNumber *duration=notification.userInfo[UIKeyboardAnimationDurationUserInfoKey];
 NSTimeInterval seconds=[duration isKindOfClass:NSNumber.class]?duration.doubleValue:0;
 if(!preparing||!isfinite(seconds)||seconds<=0)return NO;
 NSUInteger generation=_generation,epoch=_keyboardEventEpoch,transition=_keyboardViewportTransitionSerial,entrySerial=_keyboardPromotionSerial;
 PVSplitSession *sessionA=_sessionA,*sessionB=_sessionB;
 BOOL hostA=PVRegionHostsKeyboard(self.regionA),hostB=PVRegionHostsKeyboard(self.regionB);
 if(hostA==hostB)return NO;NSInteger pane=hostA?0:1;
 PVSplitSession *selected=pane==0?sessionA:sessionB;
 if(![selected.bundleID isEqualToString:@"com.ss.iphone.ugc.Aweme"])return NO;
 [self adoptKeyboardRegion];
 if(_generation!=generation||_keyboardEventEpoch!=epoch||_keyboardViewportTransitionSerial!=transition||_keyboardPromotionSerial!=entrySerial||_keyboardPromotionPending||_sessionA!=sessionA||_sessionB!=sessionB||_focusedRegion!=pane||_lastKeyboardNotification!=notification||_keyboardEarlyTerminalSeen||_keyboardEarlyAttemptConsumed||!_keyboardDown||_keyboardFullScreen||_dividerDragActive||!_active||_starting||_keyboardSuspended||_keyboardViewportTransitioning||_systemOverlaySuspended||_suspendedByHome||_systemInterruptionPending||_systemResumeInProgress||_keyboardPromotionSuppressedUntilHide)return NO;
 // Consume before any later external call; duplicate Will cannot enqueue twice.
 self.keyboardEarlyAttemptConsumed=YES;self.keyboardPromotionPending=YES;
 NSUInteger serial=++self.keyboardPromotionSerial;
 NSTimeInterval deadline=NSProcessInfo.processInfo.systemUptime+MIN(2.0,seconds);
 PVLog([NSString stringWithFormat:@"r560-keyboard-early-queued pane=%ld ticket=%lu uptime=%.6f",(long)pane,(unsigned long)serial,NSProcessInfo.processInfo.systemUptime]);
 __weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!owner)return;
  if(!owner->_keyboardPromotionPending||owner->_keyboardPromotionSerial!=serial)return;
  // Retire only our ticket. Later callbacks never cancel a new owner's ticket.
  [owner cancelKeyboardPromotion];NSUInteger executionSerial=owner->_keyboardPromotionSerial;
  BOOL (^sameOwner)(void)=^BOOL{
   return owner->_generation==generation&&owner->_keyboardEventEpoch==epoch&&owner->_keyboardViewportTransitionSerial==transition&&owner->_sessionA==sessionA&&owner->_sessionB==sessionB&&owner->_focusedRegion==pane&&owner->_keyboardPromotionSerial==executionSerial&&owner->_active&&!owner->_starting&&!owner->_keyboardSuspended&&!owner->_keyboardViewportTransitioning&&!owner->_systemOverlaySuspended&&!owner->_suspendedByHome&&!owner->_systemInterruptionPending&&!owner->_systemResumeInProgress&&!owner->_keyboardPromotionSuppressedUntilHide&&!owner->_dividerDragActive;
  };
  BOOL (^stillPreparing)(void)=^BOOL{
   return sameOwner()&&owner->_keyboardDown&&!owner->_keyboardEarlyTerminalSeen&&!owner->_keyboardFullScreen&&NSProcessInfo.processInfo.systemUptime<deadline;
  };
  void (^fallback)(NSString *)=^(NSString *reason){
   if(!sameOwner())return;
   PVLog([NSString stringWithFormat:@"r560-keyboard-early-fallback reason=%@ ticket=%lu uptime=%.6f",reason,(unsigned long)serial,NSProcessInfo.processInfo.systemUptime]);
   if(sameOwner())[owner deferKeyboardPromotion];
  };
  if(!stillPreparing()){fallback(@"phase-or-deadline");return;}
  UIWindow *window=owner.view.window;
  if(!window||window.hidden||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||[sessionA nativeSystemActivity]!=PVSplitNativeActivityForegroundActive||[sessionB nativeSystemActivity]!=PVSplitNativeActivityForegroundActive||!stillPreparing()){fallback(@"inactive-or-stale");return;}
  BOOL freshA=PVRegionHostsKeyboard(owner.regionA),freshB=PVRegionHostsKeyboard(owner.regionB);
  NSNotification *event=owner.lastKeyboardNotification;
  BOOL freshWill=[event.name isEqualToString:UIKeyboardWillShowNotification]||[event.name isEqualToString:UIKeyboardWillChangeFrameNotification];
  CGRect end=PVKeyboardEndFrame(event),visible=CGRectIntersection(end,UIScreen.mainScreen.bounds);
  BOOL finite=isfinite(end.origin.x)&&isfinite(end.origin.y)&&isfinite(end.size.width)&&isfinite(end.size.height)&&end.size.width>0&&end.size.height>0;
  if(freshA==freshB||(freshA?0:1)!=pane||!freshWill||!finite||CGRectIsNull(visible)||CGRectGetHeight(visible)<=40||owner.view.window!=window||!stillPreparing()){fallback(@"owner-or-event");return;}
  PVLog([NSString stringWithFormat:@"r560-keyboard-early-consume pane=%ld ticket=%lu uptime=%.6f",(long)pane,(unsigned long)serial,NSProcessInfo.processInfo.systemUptime]);
  if(!stillPreparing())return;
  [owner promoteFullScreen];
  if(!sameOwner()||!owner->_keyboardDown||owner->_keyboardEarlyTerminalSeen||!owner->_keyboardFullScreen||owner->_keyboardFullScreenPane!=pane)return;
  // Only this ticket shortens local layout -> ordinary scene submit. No new
  // private API, no B1 scoped claim, no foreground request and no reopenKeyboard.
  [UIView performWithoutAnimation:^{if(sameOwner()){[owner.view setNeedsLayout];[owner.view layoutIfNeeded];}}];
  if(!sameOwner()||!owner->_keyboardDown||owner->_keyboardEarlyTerminalSeen||!owner->_keyboardFullScreen||owner->_keyboardFullScreenPane!=pane||owner.view.window!=window||NSProcessInfo.processInfo.systemUptime>=deadline)return;
  BOOL submitted=[selected flushPendingViewportGeometry];
  if(!sameOwner())return;
  PVLog([NSString stringWithFormat:@"r560-keyboard-early-submitted pane=%ld ticket=%lu accepted=%d terminalSeen=%d uptime=%.6f pixel-ready-unverified input-runtime-unverified",(long)pane,(unsigned long)serial,submitted,owner->_keyboardEarlyTerminalSeen,NSProcessInfo.processInfo.systemUptime]);
 });
 return YES;
}
- (void)deferKeyboardPromotion {
 if(!self.active||self.starting||self.keyboardSuspended||self.keyboardViewportTransitioning||self.systemOverlaySuspended||self.suspendedByHome||self.systemInterruptionPending||self.systemResumeInProgress||self.keyboardPromotionSuppressedUntilHide||!self.keyboardDown)return;
 [self adoptKeyboardRegion];
 NSInteger pane=self.focusedRegion;
 if(pane<0||pane>1)return;
 BOOL landscape=CGRectGetWidth(self.view.bounds)>CGRectGetHeight(self.view.bounds);
 if(self.keyboardFullScreen&&self.keyboardFullScreenPane==pane&&self.keyboardFullScreenLandscape==landscape)return;
 if(self.keyboardPromotionPending)return;
 self.keyboardPromotionPending=YES;
 NSUInteger serial=++self.keyboardPromotionSerial,generation=self.generation,epoch=self.keyboardEventEpoch,transition=self.keyboardViewportTransitionSerial;
 PVSplitSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 NSTimeInterval delay=MAX(0.12,MAX(self.keyboardShowSettlingUntil,self.keyboardModeSettlingUntil)-NSProcessInfo.processInfo.systemUptime);
 PVLog([NSString stringWithFormat:@"r557-keyboard-promotion-deferred delay=%.2f pane=%ld serial=%lu",delay,(long)pane,(unsigned long)serial]);
 __weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;
  if(!owner||!owner.keyboardPromotionPending||owner.keyboardPromotionSerial!=serial)return;
  [owner cancelKeyboardPromotion];
  if(owner.generation!=generation||owner.keyboardEventEpoch!=epoch||owner.keyboardViewportTransitionSerial!=transition||owner.sessionA!=sessionA||owner.sessionB!=sessionB||owner.focusedRegion!=pane)return;
  if(!owner.active||owner.starting||owner.keyboardSuspended||owner.keyboardViewportTransitioning||owner.systemOverlaySuspended||owner.suspendedByHome||owner.systemInterruptionPending||owner.systemResumeInProgress||owner.keyboardPromotionSuppressedUntilHide||!owner.keyboardDown)return;
  if(!owner.view.window||owner.view.window.hidden||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||[sessionA nativeSystemActivity]!=PVSplitNativeActivityForegroundActive||[sessionB nativeSystemActivity]!=PVSplitNativeActivityForegroundActive)return;
  NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
  if(now<MAX(owner.keyboardShowSettlingUntil,owner.keyboardModeSettlingUntil)){[owner deferKeyboardPromotion];return;}
  CGFloat height=PVWindowServerKeyboardHeight();BOOL known=isfinite(height)&&height>=0;
  if(known&&height<=60)return;
  NSNotification *event=owner.lastKeyboardNotification;
  BOOL terminal=[event.name isEqualToString:UIKeyboardDidShowNotification]||[event.name isEqualToString:UIKeyboardDidChangeFrameNotification];
  CGRect end=PVKeyboardEndFrame(event),visible=CGRectIntersection(end,UIScreen.mainScreen.bounds);
  BOOL finite=isfinite(end.origin.x)&&isfinite(end.origin.y)&&isfinite(end.size.width)&&isfinite(end.size.height)&&end.size.width>0&&end.size.height>0;
  BOOL noticeVisible=owner.keyboardVisibleTerminal&&terminal&&finite&&PVKeyboardGeometryShown(event)&&!CGRectIsNull(visible)&&CGRectGetHeight(visible)>40;
  BOOL physicalVisible=known&&height>60&&owner.keyboardVisibleScreenSamples>=2;
  if(!noticeVisible&&!physicalVisible){PVLog(@"r557-keyboard-promotion-wait-terminal-evidence");return;}
  NSInteger actualPane=[owner keyboardOwningRegion];
  if(actualPane>=0&&actualPane!=pane){
   owner.keyboardVisibleTerminal=NO;owner.keyboardVisibleScreenSamples=0;
   [owner adoptKeyboardRegion];
   PVLog(@"r557-keyboard-promotion-owner-changed-wait-fresh-evidence");return;
  }
  if(owner.focusedRegion!=pane)return;
  PVLog([NSString stringWithFormat:@"r557-keyboard-promotion-confirmed source=%@ pane=%ld",noticeVisible?@"did-notification":@"screen-double-sample",(long)pane]);
  [owner promoteFullScreen];
 });
}
- (void)confirmKeyboardPresence {
 if (!self.active || self.starting) return;
 if (self.keyboardConfirmationSeen < self.keyboardConfirmationNeeded) return;
 if (self.keyboardDown) [self deferKeyboardPromotion]; else {[self cancelKeyboardPromotion];[self restoreSplit];}
}
// R5.20: splitting and promoting are explicit and idempotent, so a missed or lying
// event can never leave the editor stuck full screen.
- (BOOL)keyboardRequiresStableViewportForPane:(NSInteger)pane {
 // R5.51: no app-specific veto. Both QQ and Douyin need a full input canvas;
 // a 20-percent pane cannot contain the physical system keyboard.
 // An unknown region is not an eligible fullscreen input owner.
 return pane<0||pane>1;
}
- (void)promoteFullScreen {
 if (!self.active || self.starting || self.keyboardSuspended || self.keyboardViewportTransitioning || self.keyboardPromotionSuppressedUntilHide) return;
 BOOL landscape = CGRectGetWidth(self.view.bounds) > CGRectGetHeight(self.view.bounds);
 // R5.57: the deferred ticket already verified ownership. Never adopt a
 // different keyboard owner after that ticket's final pane check.
 // R5.23: pane numbers are region identities, not swapped screen positions.
 NSInteger pane = self.focusedRegion;
 // Unknown input ownership is not permission to resize the first application.
 if(pane<0||pane>1)return;
 if([self keyboardRequiresStableViewportForPane:pane]){
  // Keep native focus/keyboard routing; do not dismiss, reparent or foreground.
  if(self.keyboardFullScreen)[self restoreSplit];
  return;
 }
 if (self.keyboardFullScreen) {
  if (self.keyboardFullScreenLandscape == landscape && self.keyboardFullScreenPane == pane) return;
  self.keyboardFullScreenPane = pane;
  self.keyboardFullScreenLandscape = landscape;
  self.keyboardModeSettlingUntil=NSProcessInfo.processInfo.systemUptime+0.75;
  [self relayoutAfterKeyboard];
  return;
 }
 self.ratioBeforeKeyboard = self.ratio;
 self.keyboardFullScreen = YES;
 self.keyboardModeSettlingUntil=NSProcessInfo.processInfo.systemUptime+0.75;
 self.keyboardFullScreenPane = pane;
 self.keyboardFullScreenLandscape = landscape;
 self.keyboardCollapsePending = NO;
 PVLog([NSString stringWithFormat:@"r520-keyboard-mode fullscreen pane=%ld focus=%ld ratio=%.2f", (long)self.keyboardFullScreenPane, (long)self.focusedRegion, (double)self.ratio]);
 [self relayoutAfterKeyboard];
}
- (void)restoreSplit {
 if (!self.active || self.starting || !self.keyboardFullScreen) return;
 self.keyboardCollapsePending = NO;
 if (self.keyboardFullScreen) {
  if (self.ratioBeforeKeyboard > 0 && self.ratioBeforeKeyboard < 1) self.ratio = MIN(0.80, MAX(0.20, self.ratioBeforeKeyboard));
  PVLog([NSString stringWithFormat:@"r520-keyboard-mode split focus=%ld ratio=%.2f", (long)self.focusedRegion, (double)self.ratio]);
 }
 self.keyboardFullScreen = NO;
 self.keyboardModeSettlingUntil=NSProcessInfo.processInfo.systemUptime+0.75;
 self.keyboardFullScreenPane = -1;
 self.keyboardFullScreenLandscape = NO;
 self.ratioBeforeKeyboard = 0;
 [self relayoutAfterKeyboard];
}
- (void)resetKeyboardPromotionForRotation {
 // Rotation changes the coordinate space. Forget the temporary promotion and
 // its evidence, not the two live sessions, focus, swapped content or keyboard.
 [self stopKeyboardPoll];[self cancelKeyboardCollapse];self.keyboardModeSettlingUntil=0;self.keyboardEventEpoch+=2;
 if(self.keyboardFullScreen&&self.ratioBeforeKeyboard>0&&self.ratioBeforeKeyboard<1)
  self.ratio=MIN(0.80,MAX(0.20,self.ratioBeforeKeyboard));
 self.keyboardFullScreen=NO;self.keyboardFullScreenPane=-1;self.keyboardFullScreenLandscape=NO;self.ratioBeforeKeyboard=0;
 self.keyboardDown=NO;self.keyboardConfirmationNeeded=0;self.keyboardConfirmationSeen=0;
 self.keyboardFrameValid=NO;self.keyboardScreenFrame=CGRectZero;self.keyboardOcclusion=0;
 self.lastKeyboardNotification=nil;self.keyboardPromotionSuppressedUntilHide=YES;
 // Do not dismiss input or raise the overlay window over a still-live keyboard.
 PVLog(@"r549-rotation-keyboard-promotion-reset");
}
- (void)rearmKeyboardPromotionIfPhysicallyHidden {
 // Absence-only sampling: never promote, change focus, or reenter layout here.
 if(!self.active||self.starting||self.keyboardViewportTransitioning||self.systemOverlaySuspended||self.suspendedByHome)return;
 CGFloat height=PVWindowServerKeyboardHeight();
 if(isfinite(height)&&height>=0&&height<=60)self.keyboardPromotionSuppressedUntilHide=NO;
}
- (void)relayoutAfterKeyboard {
 // R5.24: UIKit coalesces dirty views before display. The normal layout pass also
 // updates keyboard targets; do not force a synchronous pass or queue a second one.
 [self.view setNeedsLayout];
}
- (void)resumeKeyboardPlacement {self.keyboardSuspended=NO;[self updateKeyboardTargets];}
- (void)viewSafeAreaInsetsDidChange {[super viewSafeAreaInsetsDidChange];[self.view setNeedsLayout];}
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
 [self cancelDividerDrag];
 [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
 [self clearSwapCovers];
 UIWindowScene *scene=self.view.window.windowScene;
 PVLog([NSString stringWithFormat:@"r557-rotation-will target=%@ current=%@ window=%@ scene=%ld sceneBounds=%@ device=%ld",NSStringFromCGSize(size),NSStringFromCGRect(self.view.bounds),NSStringFromCGRect(self.view.window.bounds),(long)scene.interfaceOrientation,NSStringFromCGRect(scene.coordinateSpace.bounds),(long)UIDevice.currentDevice.orientation]);
 NSUInteger transition=++self.keyboardViewportTransitionSerial;
 NSUInteger activitySerial=++self.rotationActivityGraceSerial;
 self.rotationActivityGraceUntil=(self.active&&!self.starting)?NSProcessInfo.processInfo.systemUptime+2.0:0;
 self.keyboardViewportTransitioning=YES;self.keyboardEventEpoch|=1;[self resetKeyboardPromotionForRotation];
 // Fence the native hosts BEFORE UIKit changes their bounds. Completion from
 // an older rotation or stopped pair must not clear a newer transition fence.
 NSUInteger generation=self.generation;
 PVSplitSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 NSUInteger tokenA=[sessionA beginViewportTransition],tokenB=[sessionB beginViewportTransition];
 void (^finishRotation)(void)=^{
  if(self.generation!=generation||self.sessionA!=sessionA||self.sessionB!=sessionB||self.keyboardViewportTransitionSerial!=transition)return;
  // Notifications arriving in the old space cannot outlive this completion.
  [self resetKeyboardPromotionForRotation];self.keyboardViewportTransitioning=NO;
  [self rearmKeyboardPromotionIfPhysicallyHidden];self.keyboardEventEpoch++;
  [self.view setNeedsLayout];[self.view layoutIfNeeded];
  [sessionA endViewportTransition:tokenA];[sessionB endViewportTransition:tokenB];
  // A single scene can briefly report background AFTER geometry acknowledgement.
  // Never extend the original rotation budget or foreground it ourselves.
  self.rotationActivityGraceUntil=MIN(self.rotationActivityGraceUntil,NSProcessInfo.processInfo.systemUptime+0.65);
  NSTimeInterval remaining=MAX(0,self.rotationActivityGraceUntil-NSProcessInfo.processInfo.systemUptime);
  __weak typeof(self) weakSelf=self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(remaining*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   typeof(self) owner=weakSelf;
   if(!owner||owner.generation!=generation||owner.sessionA!=sessionA||owner.sessionB!=sessionB||owner.rotationActivityGraceSerial!=activitySerial||!owner.active||owner.starting||owner.suspendedByHome)return;
   if(owner.systemInterruptionPending||owner.systemOverlaySuspended)[owner evaluateNativeSystemInterruption];
  });
  [self scheduleKeyboardPoll];
 };
 BOOL coordinated=[coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context){
  if(self.generation!=generation||self.sessionA!=sessionA||self.sessionB!=sessionB||self.keyboardViewportTransitionSerial!=transition)return;
  [self.view setNeedsLayout];[self.view layoutIfNeeded];
 } completion:^(id<UIViewControllerTransitionCoordinatorContext> context){finishRotation();}];
 if(!coordinated)dispatch_async(dispatch_get_main_queue(),finishRotation);
}
- (void)sceneInterrupted:(NSString *)message {
 if(!NSThread.isMainThread){__weak typeof(self) weakSelf=self;dispatch_async(dispatch_get_main_queue(),^{[weakSelf sceneInterrupted:message];});return;}
 if(!self.active||self.suspendedByHome)return;
 if(self.starting){
  // Close the handoff gate NOW; defer scene teardown off the observer stack.
  self.initialStartAbortRequested=YES;
  NSUInteger generation=self.generation;__weak typeof(self) weakSelf=self;
  dispatch_async(dispatch_get_main_queue(),^{[weakSelf cancelInitialPairStartForGeneration:generation message:message];});
  return;
 }
 [self pausePairForSystemEvent:message];
}
- (void)pausePairForSystemEvent:(NSString *)message {
 [self cancelDividerDrag];
 if(!self.active)return;
 [self clearSwapCovers];
 if(!self.systemInterruptionPending&&!self.systemOverlaySuspended)self.systemInterruptionStarted=NSProcessInfo.processInfo.systemUptime;
 self.systemInterruptionPending=YES;
 [self cancelKeyboardCollapse];
 [self.sessionA pauseForSystemInterruption];[self.sessionB pauseForSystemInterruption];[self stopKeyboardPoll];
 if(!self.systemInterruptionTimer){self.systemInterruptionTimer=[NSTimer timerWithTimeInterval:0.50 target:self selector:@selector(systemInterruptionTick:) userInfo:nil repeats:YES];[[NSRunLoop mainRunLoop] addTimer:self.systemInterruptionTimer forMode:NSRunLoopCommonModes];}
 PVLog([NSString stringWithFormat:@"r525-system-interruption-pending %@",message?:@"unknown"]);
 [self evaluateNativeSystemInterruption];
}
- (void)systemInterruptionTick:(NSTimer *)timer {
 if(!self.active||self.starting){[timer invalidate];if(self.systemInterruptionTimer==timer)self.systemInterruptionTimer=nil;return;}
 [self evaluateNativeSystemInterruption];
}
- (void)evaluateNativeSystemInterruption {
 if(!self.active||self.starting)return;
 if(PVSystemDeviceLocked()){PVLog(@"r525-device-locked-stop-pair");[self stopPair];return;}
 if(self.suspendedByHome)return;
 BOOL panel=PVSystemSplitInterruptionActive();
 PVSplitNativeActivity a=[self.sessionA nativeSystemActivity],b=[self.sessionB nativeSystemActivity];
 if(a!=PVSplitNativeActivityUnknown&&b!=PVSplitNativeActivityUnknown)self.nativeUnknownReads=0;
 BOOL background=a==PVSplitNativeActivityBackground||b==PVSplitNativeActivityBackground;
 BOOL geometryInactive=(a==PVSplitNativeActivityForegroundActive||(a==PVSplitNativeActivityForegroundInactive&&[self.sessionA isTransientViewportGeometryReadbackPending]))&&
  (b==PVSplitNativeActivityForegroundActive||(b==PVSplitNativeActivityForegroundInactive&&[self.sessionB isTransientViewportGeometryReadbackPending]));
 if(!panel&&!background&&!self.systemInterruptionPending&&!self.systemOverlaySuspended&&geometryInactive&&
    (a==PVSplitNativeActivityForegroundInactive||b==PVSplitNativeActivityForegroundInactive)){
  // The session observer AND this periodic classifier share the same fixed budget.
  PVLog(@"r552-controller-geometry-inactive-deferred");return;
 }
 if(panel||(!background&&(a==PVSplitNativeActivityForegroundInactive||b==PVSplitNativeActivityForegroundInactive))){
  self.systemInterruptionPending=YES;
  if(!self.systemOverlaySuspended){
   self.systemOverlaySuspended=YES;[self stopKeyboardPoll];[self.sessionA pauseForSystemInterruption];[self.sessionB pauseForSystemInterruption];
   PVLog([NSString stringWithFormat:@"r529-transient-preserve panel=%d A=%ld B=%ld",panel,(long)a,(long)b]);
  }
  return;
 }
 BOOL singleBackgroundWithActivePeer=(a==PVSplitNativeActivityBackground&&b==PVSplitNativeActivityForegroundActive)||(b==PVSplitNativeActivityBackground&&a==PVSplitNativeActivityForegroundActive);
 if(!panel&&singleBackgroundWithActivePeer&&self.view.window&&!self.view.window.hidden&&!self.split.hidden&&NSProcessInfo.processInfo.systemUptime<self.rotationActivityGraceUntil){
  // Preserve the visible pair for one bounded post-rotation classification.
  // The interrupted session remains paused: no fake active state or foreground request.
  self.systemInterruptionPending=YES;
  PVLog([NSString stringWithFormat:@"r552-rotation-background-deferred A=%ld B=%ld remaining=%.3f",(long)a,(long)b,self.rotationActivityGraceUntil-NSProcessInfo.processInfo.systemUptime]);
  return;
 }
 if(a==PVSplitNativeActivityBackground||b==PVSplitNativeActivityBackground){
  PVLog([NSString stringWithFormat:@"r529-background-minimize A=%ld B=%ld uptime=%.3f",(long)a,(long)b,NSProcessInfo.processInfo.systemUptime]);
  [self minimizePairToLauncher];return;
 }
 // Unknown is not Home: keep paused briefly, then expose an explicit retry entry.
 if(a==PVSplitNativeActivityUnknown||b==PVSplitNativeActivityUnknown){
  self.systemInterruptionPending=YES;[self.sessionA pauseForSystemInterruption];[self.sessionB pauseForSystemInterruption];[self stopKeyboardPoll];
  if(++self.nativeUnknownReads>=4){[self minimizePairToLauncher];self.launcher.accessibilityLabel=@"场景状态不可读，点按重新确认分屏";PVLog(@"r529-scene-state-unreadable-explicit-retry-not-a-home-classification");}
  return;
 }
 if(a==PVSplitNativeActivityForegroundActive&&b==PVSplitNativeActivityForegroundActive&&(self.systemInterruptionPending||self.systemOverlaySuspended))
  [self resumePairAfterTransientOverlay];
}
- (void)minimizePairToLauncher {
 [self cancelDividerDrag];
 if(!self.active||self.suspendedByHome)return;
 self.systemInterruptionPending=NO;self.systemOverlaySuspended=NO;self.suspendedByHome=YES;
 [self clearSwapCovers];[self releaseOrientationGeometryForReason:@"minimize-pair"];
 self.rotationActivityGraceUntil=0;self.rotationActivityGraceSerial++;
 [self.sessionA pauseForSystemInterruption];[self.sessionB pauseForSystemInterruption];[self stopKeyboardPoll];
 self.split.hidden=YES;self.configuration.hidden=YES;[self pv_showLauncher];
 [self.launcher setTitle:@"⚽️" forState:UIControlStateNormal];self.launcher.accessibilityLabel=@"恢复分屏";
 self.launcher.layer.cornerRadius=24;PVSetOverlayKeyFocus(NO);PVSetSplitPresentationActive(NO);
 [self.view setNeedsLayout];PVLog(@"r525-home-minimize-native-scenes-retained-on-launcher");
}
- (void)stageBubbleResumeForGeneration:(NSUInteger)generation completion:(void (^)(void))completion {
 NSAssert(NSThread.isMainThread,@"Bubble presentation is main-thread only");
 if(self.generation!=generation||!self.active||!self.suspendedByHome||!self.systemResumeInProgress)return;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!self.view.window||self.view.window.hidden){
  [self finishPairResume:NO message:@"恢复显示准备被系统界面打断" generation:generation home:YES];return;
 }
 self.bubbleResumePresentationStaged=YES;NSUInteger serial=++self.bubbleResumePresentationSerial;
 NSArray<UIView *> *shells=@[self.split,self.regionA,self.regionB];
 self.bubbleResumeBackgrounds=@[self.split.backgroundColor?:UIColor.clearColor,self.regionA.backgroundColor?:UIColor.clearColor,self.regionB.backgroundColor?:UIColor.clearColor];
 self.bubbleResumeOpaqueFlags=@[@(self.split.opaque),@(self.regionA.opaque),@(self.regionB.opaque)];
 self.bubbleResumeInteractionEnabled=self.split.userInteractionEnabled;
 __weak typeof(self) weakSelf=self;
 // R5.32: publish the retained native host tree BEFORE asking apps to foreground.
 // This CA transaction is a local display-order fence, NOT a remote first-frame signal.
 [CATransaction begin];[CATransaction setDisableActions:YES];
 [CATransaction setCompletionBlock:^{
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) owner=weakSelf;
   if(!owner||owner.generation!=generation||owner.bubbleResumePresentationSerial!=serial||!owner.bubbleResumePresentationStaged)return;
   if(!owner.active||!owner.suspendedByHome||!owner.systemResumeInProgress)return;
   if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!owner.view.window||owner.view.window.hidden){
    [owner finishPairResume:NO message:@"恢复显示提交后收到系统中断" generation:generation home:YES];return;
   }
   PVLog([NSString stringWithFormat:@"r532-bubble-display-committed-before-foreground serial=%lu uptime=%.3f",(unsigned long)serial,NSProcessInfo.processInfo.systemUptime]);
   if(completion)completion();
  });
 }];
 // An empty local shell must not replace Home with a full-screen black fill.
 // The real presenter views are retained, visible and never replaced by snapshots.
 for(UIView *shell in shells){shell.backgroundColor=UIColor.clearColor;shell.opaque=NO;}
 self.split.userInteractionEnabled=NO;
 PVSetSplitPresentationActive(YES);self.split.hidden=NO;
 [self.view setNeedsLayout];[self.view layoutIfNeeded];
 [CATransaction commit];
 PVLog([NSString stringWithFormat:@"r532-bubble-native-host-staged serial=%lu uptime=%.3f",(unsigned long)serial,NSProcessInfo.processInfo.systemUptime]);
}
- (void)finishBubbleResumePresentation:(BOOL)success {
 NSAssert(NSThread.isMainThread,@"Bubble presentation cleanup is main-thread only");
 self.bubbleResumePresentationSerial++;
 if(!self.bubbleResumePresentationStaged)return;
 self.bubbleResumePresentationStaged=NO;
 NSArray<UIView *> *shells=@[self.split,self.regionA,self.regionB];
 NSArray<UIColor *> *backgrounds=self.bubbleResumeBackgrounds;NSArray<NSNumber *> *opaque=self.bubbleResumeOpaqueFlags;
 self.bubbleResumeBackgrounds=nil;self.bubbleResumeOpaqueFlags=nil;
 [UIView performWithoutAnimation:^{
  if(!success){self.split.hidden=YES;PVSetSplitPresentationActive(NO);}
  for(NSUInteger index=0;index<shells.count;index++){
   if(index<backgrounds.count)shells[index].backgroundColor=backgrounds[index];
   if(index<opaque.count)shells[index].opaque=opaque[index].boolValue;
  }
  self.split.userInteractionEnabled=self.bubbleResumeInteractionEnabled;
  [self updatePaneCorners];
 }];
 PVLog(success?@"r532-bubble-display-handoff-hosting-confirmed":@"r532-bubble-display-cancelled-return-to-launcher");
}
- (void)finishPairResume:(BOOL)success message:(NSString *)message generation:(NSUInteger)generation home:(BOOL)home {
 if(self.generation!=generation||!self.active)return;
 self.systemResumeInProgress=NO;
 if(home)[self finishBubbleResumePresentation:success];
 if(!success){
  PVLog([@"r525-resume-unconfirmed:" stringByAppendingString:message?:@"unknown"]);self.status.text=message?:@"分屏未恢复";
  if(PVSystemDeviceLocked()){[self stopPair];[self openPanel];return;}
  if(PVSystemSplitInterruptionActive()){if(self.suspendedByHome)self.split.hidden=YES;self.systemOverlaySuspended=YES;return;}
  if([self.sessionA isAttached]&&[self.sessionB isAttached]){
   [self.sessionA pauseForSystemInterruption];[self.sessionB pauseForSystemInterruption];[self stopKeyboardPoll];
   self.systemInterruptionPending=YES;self.systemOverlaySuspended=YES;
   if(!self.suspendedByHome&&([self.sessionA nativeSystemActivity]==PVSplitNativeActivityBackground||[self.sessionB nativeSystemActivity]==PVSplitNativeActivityBackground))[self minimizePairToLauncher];
   PVLog(@"r529-resume-interrupted-retained-without-forced-foreground");return;
  }
  [self stopPair];[self openPanel];return;
 }
 self.systemInterruptionPending=NO;self.systemOverlaySuspended=NO;self.suspendedByHome=NO;
 self.split.hidden=NO;[self pv_showLauncher];[self.launcher setTitle:@"⚽️" forState:UIControlStateNormal];self.launcher.accessibilityLabel=@"打开 PV 分屏设置";
 PVSetSplitPresentationActive(YES);PVSetOverlayKeyFocus(NO);[self.view setNeedsLayout];[self rearmKeyboardPromotionIfPhysicallyHidden];[self scheduleKeyboardPoll];
 PVLog(home?@"r525-home-resume-hosting-confirmed":@"r525-system-overlay-resume-hosting-confirmed");
}
- (void)resumePairFromLauncher {
 if(!self.active||!self.suspendedByHome||self.systemResumeInProgress)return;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
 self.systemResumeInProgress=YES;NSUInteger generation=self.generation;__block NSInteger pending=2;__block BOOL okay=YES;__block NSString *reason=nil;
 void (^done)(BOOL,NSString *)=^(BOOL success,NSString *message){if(generation!=self.generation)return;if(!success){okay=NO;reason=message;}if(--pending==0)[self finishPairResume:okay message:reason generation:generation home:YES];};
 __weak typeof(self) weakSelf=self;
 [self stageBubbleResumeForGeneration:generation completion:^{
  typeof(self) owner=weakSelf;if(!owner||owner.generation!=generation)return;
  [owner.sessionA resumeAfterSystemInterruption:done];[owner.sessionB resumeAfterSystemInterruption:done];
  PVLog(@"r525-home-resume-requested-from-floating-bubble");
 }];
}
- (void)resumePairAfterTransientOverlay {
 if(!self.active||self.suspendedByHome||self.systemResumeInProgress)return;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
 if([self.sessionA nativeSystemActivity]!=PVSplitNativeActivityForegroundActive||[self.sessionB nativeSystemActivity]!=PVSplitNativeActivityForegroundActive)return;
 self.systemResumeInProgress=YES;NSUInteger generation=self.generation;__block NSInteger pending=2;__block BOOL okay=YES;__block NSString *reason=nil;
 void (^done)(BOOL,NSString *)=^(BOOL success,NSString *message){if(generation!=self.generation)return;if(!success){okay=NO;reason=message;}if(--pending==0)[self finishPairResume:okay message:reason generation:generation home:NO];};
 PVLog(@"r529-transient-resume-only-native-active-scenes");
 [self.sessionA resumeForegroundAfterSystemInterruption:done];[self.sessionB resumeForegroundAfterSystemInterruption:done];
}
- (void)showLaunchHint:(NSString *)message {
 if(!message.length)return;
 if(!self.launchHint){
  self.launchHint=[UILabel new];self.launchHint.numberOfLines=0;self.launchHint.textAlignment=NSTextAlignmentCenter;
  self.launchHint.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];self.launchHint.textColor=UIColor.labelColor;
  self.launchHint.backgroundColor=UIColor.secondarySystemBackgroundColor;self.launchHint.layer.cornerRadius=16;self.launchHint.clipsToBounds=YES;
  self.launchHint.userInteractionEnabled=NO;self.launchHint.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleBottomMargin;
  [self.view addSubview:self.launchHint];
 }
 self.launchHint.frame=CGRectMake(24,self.view.safeAreaInsets.top+12,MAX(1,CGRectGetWidth(self.view.bounds)-48),76);
 self.launchHint.text=message;self.launchHint.hidden=NO;[self.view bringSubviewToFront:self.launchHint];
 NSUInteger serial=++self.launchHintSerial;__weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(owner&&owner.launchHintSerial==serial)owner.launchHint.hidden=YES;
 });
}
- (void)launcherTapped {
 NSAssert(NSThread.isMainThread,@"Floating launcher is main-thread only");
 if(self.nativeEntryOnly)return;
 [self invalidateMenuAction];
 if(self.starting||self.presentedViewController)return;
 // Existing Home restoration/menu always wins over arming a different pair.
 if(self.active){[self openPanel];return;}
 if(self.homeLaunch.isArmed){[self.homeLaunch cancel];[self showLaunchHint:@"已取消选择第二个应用"];return;}
 [self beginHomeSelection];
}
- (void)beginHomeSelection {
 NSAssert(NSThread.isMainThread,@"Home selection is main-thread only");
 if(self.active||self.starting||self.presentedViewController)return;
 self.configuration.hidden=YES;PVSetOverlayKeyFocus(NO);
 __weak typeof(self) weakSelf=self;
 [self.homeLaunch beginWithSelection:^(NSString *first,NSString *second){
  typeof(self) owner=weakSelf;if(!owner||owner.active||owner.starting||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
  owner.bundleIDs=@[first,second];owner.names=@[first,second];[owner updateChoices];
  owner.launchHintSerial++;owner.launchHint.hidden=YES;
  PVLog([NSString stringWithFormat:@"r534-desktop-pair-selected A=%@ B=%@",first,second]);
  [owner startPair];
 } status:^(NSString *message,BOOL armed){
  typeof(self) owner=weakSelf;if(!owner)return;
  [owner.launcher setTitle:@"⚽️" forState:UIControlStateNormal];[owner scheduleLauncherFade];
  owner.launcher.accessibilityLabel=armed?@"等待桌面选择第二个应用，点按取消":@"将当前应用挂起，回桌面选择另一个应用分屏";
  if(message.length)[owner showLaunchHint:message];
 }];
}
// r602：原生入口。first 来自手势提交时的前台应用；
// 第二个应用用面板直接选，绝不再走"请求 Home + 等桌面点图标"那条会把上划吃掉的路。
- (void)beginNativeEntryWithFirstBundleID:(NSString *)firstBundleID {
 NSAssert(NSThread.isMainThread,@"Native entry is main-thread only");
 if(self.active||self.starting||self.presentedViewController||!firstBundleID.length)return;
 if(PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
 [self loadViewIfNeeded];
 [self.homeLaunch cancel];
 NSString *remembered=[[NSUserDefaults standardUserDefaults] stringForKey:@"PVLastPairBundle"];
 if(remembered.length&&![remembered isEqualToString:firstBundleID]){
  self.bundleIDs=@[firstBundleID,remembered];
  self.names=@[firstBundleID,remembered];
  [self updateChoices];
  PVLog([NSString stringWithFormat:@"r603-native-direct-pair A=%@ B=%@",firstBundleID,remembered]);
  // r620：不要在系统 transaction completion 回调栈内同步 stopPair/startPair。
  // UIKit/FBScene 的 scene lease 回收在该栈内会抛 NSInvalidArgumentException；
  // 延迟到下一个 main-queue turn，保持系统手势提交先返回。
  __weak typeof(self) weakSelf= self;
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) owner=weakSelf;
   if(!owner||owner.active||owner.starting||owner.presentedViewController||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive())return;
   PVLog([NSString stringWithFormat:@"r620-native-direct-pair-start A=%@ B=%@",firstBundleID,remembered]);
   @try{[owner startPair];}
   @catch(NSException *exception){PVLog([NSString stringWithFormat:@"r620-start-pair-exception name=%@ reason=%@",exception.name,exception.reason?:@"<none>"]);}
  });
  return;
 }
 PVSetOverlayPassThrough(NO);
 PVSetOverlayKeyFocus(YES);
 __weak typeof(self) weakSelf=self;
 PVAppPickerController *picker=[[PVAppPickerController alloc] initWithSelection:^(PVAppRecord *record){
  typeof(self) strongSelf=weakSelf;if(!strongSelf)return;
  if([record.bundleID isEqualToString:firstBundleID]){strongSelf.status.text=@"两个区域请选择不同应用。";return;}
  strongSelf.bundleIDs=@[firstBundleID,record.bundleID];
  strongSelf.names=@[firstBundleID,record.name];
  [strongSelf updateChoices];
  [[NSUserDefaults standardUserDefaults] setObject:record.bundleID forKey:@"PVLastPairBundle"];
  PVLog([NSString stringWithFormat:@"r603-native-pair-selected A=%@ B=%@",firstBundleID,record.bundleID]);
  // r603：面板还在时启动宿主会打断场景转场，先关面板再起。
  [strongSelf dismissViewControllerAnimated:NO completion:^{
   typeof(strongSelf) owner=weakSelf;if(!owner)return;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.15*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
    typeof(owner) target=owner;if(!target||target.active||target.starting)return;
    @try{[target startPair];}@catch(NSException *exception){PVLog([@"r603-start-pair-exception:" stringByAppendingString:exception.name]);}
   });
  }];
 }];
 picker.title=@"选择第二个应用";
 UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:picker];
 // r604：绝不再用全屏模态——它挂在 Alert+1 覆盖窗上，不关就把整屏手势全挡死。
 navigation.modalPresentationStyle=UIModalPresentationPageSheet;
 navigation.sheetPresentationController.detents=@[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];
 navigation.sheetPresentationController.prefersGrabberVisible=YES;
 PVLog([NSString stringWithFormat:@"r602-native-entry-picker first=%@",firstBundleID]);
 [self presentViewController:navigation animated:YES completion:nil];
}
// r603：v0.1.7 重写入口时把这个方法整段删掉了，respondsToSelector 一直是 NO，球当然还在。
- (void)hideFloatingLauncher {
 NSAssert(NSThread.isMainThread,@"Launcher removal is main-thread only");
 self.nativeEntryOnly=YES;
 self.launcher.hidden=YES;self.launcher.userInteractionEnabled=NO;self.launcher.alpha=0;
 [self.launcher removeFromSuperview];
 [self cancelLauncherFade];
 self.configuration.hidden=YES;
 PVLog(@"r603-floating-launcher-removed");
}
- (void)invalidateMenuAction { self.menuActionSerial++; }
- (BOOL)isCurrentMenuAction:(NSUInteger)serial generation:(NSUInteger)generation {
 return self.menuActionSerial==serial&&self.generation==generation&&!self.active&&!self.starting&&!PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive();
}
- (void)performMenuActionAfterDismissal:(UIAlertController *)menu serial:(NSUInteger)serial generation:(NSUInteger)generation completion:(void (^)(void))completion {
 __weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!owner||![owner isCurrentMenuAction:serial generation:generation])return;
  UIViewController *presented=owner.presentedViewController;
  if(presented&&presented!=menu)return;
  if(presented==menu&&menu.isBeingDismissed){
   id<UIViewControllerTransitionCoordinator> transition=menu.transitionCoordinator;
   if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){
    typeof(self) current=weakSelf;
    if(context.isCancelled||!current||current.presentedViewController||menu.presentingViewController||![current isCurrentMenuAction:serial generation:generation])return;
    completion();
   }])return;
  }
  if(presented==menu){
   [owner dismissViewControllerAnimated:NO completion:^{
    typeof(self) current=weakSelf;
    if(!current||current.presentedViewController||menu.presentingViewController||![current isCurrentMenuAction:serial generation:generation])return;
    completion();
   }];return;
  }
  if(menu.presentingViewController)return;
  if(![owner isCurrentMenuAction:serial generation:generation])return;
  completion();
 });
}
- (void)reselectApplicationsFromSplitFromMenu:(UIAlertController *)menu {
 if(!self.active||self.bundleIDs.count!=2)return;
 // Capture the visibly upper/left pane BEFORE stopPair clears swapped.
 NSString *keep=[self.bundleIDs[self.swapped?1:0] copy];NSArray<NSString *> *pair=[self.bundleIDs copy];
 [self stopPair];self.configuration.hidden=YES;[self pv_showLauncher];PVSetOverlayKeyFocus(NO);
 NSUInteger serial=self.menuActionSerial,generation=self.generation;__weak typeof(self) weakSelf=self;
 [self performMenuActionAfterDismissal:menu serial:serial generation:generation completion:^{
  typeof(self) owner=weakSelf;if(!owner||![owner isCurrentMenuAction:serial generation:generation])return;
  [owner.homeLaunch beginKeepingBundleID:keep allowedForegroundBundleIDs:pair selection:^(NSString *first,NSString *second){
   typeof(self) current=weakSelf;if(!current||![current isCurrentMenuAction:serial generation:generation])return;
   current.bundleIDs=@[first,second];current.names=@[first,second];[current updateChoices];
   current.launchHintSerial++;current.launchHint.hidden=YES;
   PVLog([NSString stringWithFormat:@"r537-reselect-selected keep=%@ second=%@",first,second]);[current startPair];
  } status:^(NSString *message,BOOL armed){
   typeof(self) current=weakSelf;if(!current||![current isCurrentMenuAction:serial generation:generation])return;
   [current.launcher setTitle:@"⚽️" forState:UIControlStateNormal];[current scheduleLauncherFade];
   current.launcher.accessibilityLabel=armed?@"保留上屏应用，等待手动选择另一个应用；点按取消":@"将当前应用挂起，回桌面选择另一个应用分屏";
   if(message.length)[current showLaunchHint:message];
  }];
 }];
}
- (void)exitSplitAndOpenFirstApplicationFromMenu:(UIAlertController *)menu {
 NSAssert(NSThread.isMainThread,@"Fullscreen exit is main-thread only");
 if(!self.active||self.starting||!self.bundleIDs.count||!menu||self.presentedViewController!=menu)return;
 NSString *bundle=[self.bundleIDs[0] copy];
 // R5.38: leave both scene leases intact while UIKit dismisses the action sheet.
 // The shared R537 validator requires an already-stopped pair; do not use it here.
 [self invalidateMenuAction];
 NSUInteger serial=self.menuActionSerial,generation=self.generation;
 NSTimeInterval requestedAt=NSProcessInfo.processInfo.systemUptime;
 __weak typeof(self) weakSelf=self;
 BOOL (^validBeforeStop)(void)=^BOOL{
  typeof(self) owner=weakSelf;
  return owner&&owner.menuActionSerial==serial&&owner.generation==generation&&owner.active&&!owner.starting&&!PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive();
 };
 __block BOOL consumed=NO;
 void (^finishDismissal)(void)=^{
  typeof(self) owner=weakSelf;
  if(consumed||!validBeforeStop()||owner.presentedViewController||menu.presentingViewController)return;
  consumed=YES;
  NSTimeInterval stopAt=NSProcessInfo.processInfo.systemUptime;
  PVLog([NSString stringWithFormat:@"r538-fullscreen-menu-dismissed bundle=%@ menu_ms=%.1f",bundle,(stopAt-requestedAt)*1000]);
  [owner stopPair];owner.configuration.hidden=YES;[owner pv_showLauncher];PVSetOverlayKeyFocus(NO);
  NSUInteger launchSerial=owner.menuActionSerial,launchGeneration=owner.generation;
  NSTimeInterval stoppedAt=NSProcessInfo.processInfo.systemUptime;
  PVLog([NSString stringWithFormat:@"r538-fullscreen-teardown-submitted teardown_ms=%.1f",(stoppedAt-stopAt)*1000]);
  // A queue turn separates teardown submission from LaunchServices. It is NOT a
  // frame-presented or FrontBoard-restoration-completed guarantee, and adds no sleep.
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) current=weakSelf;
   if(!current||current.presentedViewController||![current isCurrentMenuAction:launchSerial generation:launchGeneration])return;
   NSTimeInterval launchAt=NSProcessInfo.processInfo.systemUptime;
   PVLog([NSString stringWithFormat:@"r537-fullscreen-launch-request bundle=%@",bundle]);
   [PVAppCatalog launchBundleID:bundle completion:^(BOOL success,NSString *message){
    typeof(self) latest=weakSelf;if(!latest||![latest isCurrentMenuAction:launchSerial generation:launchGeneration])return;
    PVLog([NSString stringWithFormat:@"r538-fullscreen-launch-return accepted=%d launch_call_ms=%.1f request_elapsed_ms=%.1f",success,(NSProcessInfo.processInfo.systemUptime-launchAt)*1000,(NSProcessInfo.processInfo.systemUptime-requestedAt)*1000]);
    if(!success){latest.status.text=message;[latest openPanel];}
   }];
  });
 };
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!validBeforeStop())return;
  UIViewController *presented=owner.presentedViewController;
  if(presented&&presented!=menu)return;
  if(presented==menu&&menu.isBeingDismissed){
   id<UIViewControllerTransitionCoordinator> transition=menu.transitionCoordinator;
   if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){
    if(context.isCancelled)return;
    // UIKit can clear its presenting relation after invoking this completion.
    dispatch_async(dispatch_get_main_queue(),finishDismissal);
   }])return;
  }
  if(presented==menu){[owner dismissViewControllerAnimated:NO completion:finishDismissal];return;}
  finishDismissal();
 });
}
- (void)openPanel {
 [self invalidateMenuAction];[self.homeLaunch cancel];
 [self loadViewIfNeeded];if(self.active){if(self.suspendedByHome){[self resumePairFromLauncher];return;}[self showSplitMenu];return;}
 self.configuration.hidden=NO;[self pv_hideLauncher];PVSetOverlayKeyFocus(NO);
 [self.view setNeedsLayout];PVLog(@"r5-configuration-open");
}
- (void)closePanel {[self stopPair];self.configuration.hidden=YES;[self pv_showLauncher];PVSetOverlayKeyFocus(NO);}
- (void)chooseA {[self chooseRegion:0];}
- (void)chooseB {[self chooseRegion:1];}
- (void)chooseRegion:(NSInteger)region {
 if(self.starting)return;
 PVSetOverlayKeyFocus(YES);__weak typeof(self) weakSelf=self;
 PVAppPickerController *picker=[[PVAppPickerController alloc] initWithSelection:^(PVAppRecord *record){
  typeof(self) strongSelf=weakSelf;if(!strongSelf)return;
  if([record.bundleID isEqualToString:strongSelf.bundleIDs[1-region]]){strongSelf.status.text=@"两个区域请选择不同应用。";return;}
  NSMutableArray *ids=strongSelf.bundleIDs.mutableCopy,*names=strongSelf.names.mutableCopy;
  ids[region]=record.bundleID;names[region]=record.name;strongSelf.bundleIDs=ids;strongSelf.names=names;[strongSelf updateChoices];
 }];
 UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:picker];
 navigation.modalPresentationStyle=UIModalPresentationFullScreen;[self presentViewController:navigation animated:YES completion:nil];
}
- (void)prepareA {[self openFullscreen:0];}
- (void)prepareB {[self openFullscreen:1];}
- (void)openFullscreen:(NSInteger)region {
 NSString *bundle=self.bundleIDs[region];[self closePanel];
 [PVAppCatalog launchBundleID:bundle completion:^(BOOL success,NSString *message){if(!success){self.status.text=message;[self openPanel];}}];
}
- (void)cancelInitialPairStartForGeneration:(NSUInteger)generation message:(NSString *)message {
 NSAssert(NSThread.isMainThread,@"Initial pair cancellation is main-thread only");
 if(self.generation!=generation||!self.active||!self.starting)return;
 PVLog([@"r546-initial-pair-cancelled:" stringByAppendingString:message?:@"unknown"]);
 [self stopPair];self.status.text=[@"分屏未建立，已请求恢复：\n" stringByAppendingString:message?:@"双应用宿主未同时就绪"];
 [self openPanel];
}
- (void)confirmInitialPairStartForGeneration:(NSUInteger)generation attempt:(NSUInteger)attempt stableReads:(NSUInteger)stableReads {
 NSAssert(NSThread.isMainThread,@"Initial pair barrier is main-thread only");
 if(self.generation!=generation||!self.active||!self.starting)return;
 if(self.initialStartAbortRequested||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()||!self.view.window||self.view.window.hidden){
  [self cancelInitialPairStartForGeneration:generation message:@"双应用交接被锁屏或系统界面中断"];return;
 }
 BOOL readyA=[self.sessionA initialPairHostReady],readyB=[self.sessionB initialPairHostReady];
 if(readyA&&readyB&&stableReads>=1){
  // Both leases were observed together on two queue turns. Arming has no new
  // foreground request, snapshot, sleep, presenter replacement or scene resize.
  BOOL finishedA=[self.sessionA finishInitialPairStart];
  if(self.generation!=generation||!self.active||!self.starting)return;
  if(!finishedA||self.initialStartAbortRequested){
   [self cancelInitialPairStartForGeneration:generation message:@"首应用宿主在交接时改变，已取消而非保留黑屏"];return;
  }
  BOOL finishedB=[self.sessionB finishInitialPairStart];
  if(self.generation!=generation||!self.active||!self.starting)return;
  // Registering B's observer/keyboard priority can re-enter A's observer.
  // Re-read BOTH after both external handoffs, not only each one's return.
  if(!finishedB||self.initialStartAbortRequested||![self.sessionA initialPairHostReady]||![self.sessionB initialPairHostReady]){
   [self cancelInitialPairStartForGeneration:generation message:@"双应用宿主在最终交接时改变，已取消而非保留黑屏"];return;
  }
  if(self.generation!=generation||!self.active||!self.starting||self.initialStartAbortRequested)return;
  // R5.61: pair ownership is not temporary keyboard availability. A menu or
  // rotation must not retire focus/watchdog setup after starting becomes NO.
  NSUInteger handoffEpoch=_keyboardEventEpoch,handoffTransition=_keyboardViewportTransitionSerial;
  PVSplitSession *handoffA=_sessionA,*handoffB=_sessionB;
  BOOL (^sameHandoff)(void)=^BOOL{
   return _generation==generation&&_sessionA==handoffA&&_sessionB==handoffB&&_active&&!_starting&&!_initialStartAbortRequested;
  };
  BOOL (^sameKeyboardHandoff)(void)=^BOOL{
   return sameHandoff()&&_keyboardEventEpoch==handoffEpoch&&_keyboardViewportTransitionSerial==handoffTransition&&!_keyboardViewportTransitioning&&!_systemOverlaySuspended&&!_suspendedByHome&&!_systemInterruptionPending&&!_systemResumeInProgress;
  };
  self.starting=NO;self.startButton.enabled=YES;
  if(!sameHandoff())return;
  [self focusRegion:0];if(!sameHandoff())return;
  // An interruption may have installed this during focus; never duplicate it.
  if(!self.systemInterruptionTimer){
   self.systemInterruptionTimer=[NSTimer timerWithTimeInterval:0.50 target:self selector:@selector(systemInterruptionTick:) userInfo:nil repeats:YES];
   [[NSRunLoop mainRunLoop] addTimer:self.systemInterruptionTimer forMode:NSRunLoopCommonModes];
  }
  if(!sameHandoff())return;
  // Rotation/pause has its own guarded resume that restarts physical sampling.
  // A local menu does not: keep its poll alive, but never replay into the menu.
  // A cached Will must NEVER mint a fresh early deadline after handoff.
  if(sameKeyboardHandoff()){
   [self scheduleKeyboardPoll];if(!sameHandoff())return;
   if(sameKeyboardHandoff()&&!_keyboardSuspended){
    NSNotification *handoffEvent=_lastKeyboardNotification;
    BOOL terminal=[handoffEvent.name isEqualToString:UIKeyboardDidShowNotification]||[handoffEvent.name isEqualToString:UIKeyboardDidChangeFrameNotification]||[handoffEvent.name isEqualToString:UIKeyboardDidHideNotification];
    if(terminal)[self trackKeyboardPresence:handoffEvent];
   }
  }
  if(!sameHandoff())return;
  PVLog(@"r561-initial-keyboard-catchup terminal-only=1 owner-safe-menu-poll=1 pixel-ready-unverified input-runtime-unverified");
  if(!sameHandoff())return;
  PVLog(@"r546-initial-pair-handoff A=1 B=1 stable_reads=2 pixel-ready-unverified");
  PVLog(@"r5-two-scene-settings-committed-runtime-acceptance-required");return;
 }
 if(attempt>=24){
  [self cancelInitialPairStartForGeneration:generation message:[NSString stringWithFormat:@"双应用未同时确认原生宿主（A=%d B=%d），已取消而非保留黑屏",readyA,readyB]];return;
 }
 __weak typeof(self) weakSelf=self;NSUInteger nextStable=readyA&&readyB?stableReads+1:0;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.10*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  [weakSelf confirmInitialPairStartForGeneration:generation attempt:attempt+1 stableReads:nextStable];
 });
}
- (void)startPair {
 if(self.starting||self.active)return;
 [self stopPair];NSUInteger generation=++self.generation;self.active=YES;self.starting=YES;
 PVSetSplitPresentationActive(YES);
 // r601：成对场景进入保活集合，FBScene 总闸与去激活断言从这里开始生效。
 PVSceneKeeperBeginKeepingPair(self.bundleIDs);
 self.split.hidden=NO;self.configuration.hidden=YES;[self pv_showLauncher];self.startButton.enabled=NO;PVLog(@"r518-launcher-kept-during-split");
 PVSetOverlayKeyFocus(NO);[self setNeedsStatusBarAppearanceUpdate];[self.view setNeedsLayout];[self.view layoutIfNeeded];
 self.sessionA=[[PVSplitSession alloc] initWithBundleID:self.bundleIDs[0]];
 self.sessionB=[[PVSplitSession alloc] initWithBundleID:self.bundleIDs[1]];
 __weak typeof(self) weakSelf=self;
 void (^failed)(NSString *)=^(NSString *message){
  typeof(self) signal=weakSelf;
  if(signal&&signal.generation==generation&&signal.starting)signal.initialStartAbortRequested=YES;
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) strongSelf=weakSelf;if(!strongSelf||strongSelf.generation!=generation)return;
   if(strongSelf.systemResumeInProgress){[strongSelf finishPairResume:NO message:message generation:generation home:strongSelf.suspendedByHome];return;}
   [strongSelf stopPair];strongSelf.status.text=[@"分屏未建立，已请求恢复：\n" stringByAppendingString:message?:@"未知错误"];
   [strongSelf openPanel];
  });
 };
 self.sessionA.failureHandler=failed;self.sessionB.failureHandler=failed;
 void (^interrupted)(NSString *)=^(NSString *message){typeof(self) owner=weakSelf;if(owner&&owner.generation==generation)[owner sceneInterrupted:message];};
 self.sessionA.interruptionHandler=interrupted;self.sessionB.interruptionHandler=interrupted;
 BOOL landscape=CGRectGetWidth(self.view.bounds)>CGRectGetHeight(self.view.bounds);
 UIEdgeInsets safe=self.view.safeAreaInsets;
 UIEdgeInsets a=landscape?UIEdgeInsetsMake(safe.top,safe.left,safe.bottom,0):UIEdgeInsetsMake(safe.top,safe.left,0,safe.right);
 UIEdgeInsets b=landscape?UIEdgeInsetsMake(safe.top,0,safe.bottom,safe.right):UIEdgeInsetsMake(0,safe.left,safe.bottom,safe.right);
 UIInterfaceOrientation orientation=[self viewportOrientation];
 // R5.46: submit both initial hosts in the same main-queue turn. Neither
 // session may enter normal interruption/watchdog handling before the join.
 __block NSInteger pending=2;__block BOOL initialFailed=NO;
 void (^started)(BOOL,NSString *)=^(BOOL success,NSString *message){
  typeof(self) owner=weakSelf;
  if(!owner||owner.generation!=generation||!owner.active||!owner.starting||owner.initialStartAbortRequested||initialFailed)return;
  if(!success){initialFailed=YES;failed(message);return;}
  if(--pending!=0)return;
  [owner.view setNeedsLayout];[owner.view layoutIfNeeded];
  [owner confirmInitialPairStartForGeneration:generation attempt:0 stableReads:0];
 };
 [self.sessionA startInContainer:self.regionA orientation:orientation safeAreaInsets:a completion:started];
 if(!initialFailed&&!self.initialStartAbortRequested&&self.generation==generation&&self.active&&self.starting)
  [self.sessionB startInContainer:self.regionB orientation:orientation safeAreaInsets:b completion:started];
}
- (void)stopPair {
 [self cancelDividerDrag];
 [self invalidateMenuAction];
 self.swapCoverSerial++;[self.swapCoverA removeFromSuperview];[self.swapCoverB removeFromSuperview];self.swapCoverA=nil;self.swapCoverB=nil;
 self.orientationRequestAttempts=0;self.orientationRequestStamp=0;
 [self.homeLaunch cancel];self.launchHintSerial++;self.launchHint.hidden=YES;
 self.generation++;[self finishBubbleResumePresentation:NO];self.starting=NO;self.initialStartAbortRequested=NO;
 self.active=NO;self.swapped=NO;self.focusedRegion=-1;
 [self releaseOrientationGeometryForReason:@"stop-pair"];
 [self.systemInterruptionTimer invalidate];self.systemInterruptionTimer=nil;self.systemInterruptionPending=NO;self.systemOverlaySuspended=NO;self.suspendedByHome=NO;self.systemResumeInProgress=NO;self.systemInterruptionStarted=0;self.nativeUnknownReads=0;
 [self cancelKeyboardCollapse];self.keyboardModeSettlingUntil=0;[self stopKeyboardPoll];
 self.keyboardFullScreen=NO;self.keyboardFullScreenPane=-1;self.keyboardFullScreenLandscape=NO;self.ratioBeforeKeyboard=0;
 self.keyboardDown=NO;self.keyboardConfirmationNeeded=0;self.keyboardConfirmationSeen=0;
 self.keyboardFrameValid=NO;self.keyboardScreenFrame=CGRectZero;self.keyboardOcclusion=0;self.keyboardSuspended=NO;
 self.keyboardEarlyAttemptConsumed=NO;self.keyboardEarlyTerminalSeen=NO;
 self.lastKeyboardNotification=nil;self.keyboardViewportTransitionSerial++;self.keyboardViewportTransitioning=NO;self.keyboardPromotionSuppressedUntilHide=NO;
 self.rotationActivityGraceUntil=0;self.rotationActivityGraceSerial++;
 self.keyboardEventEpoch=(self.keyboardEventEpoch+2)&~(NSUInteger)1;
 [self updateKeyboardTargets];
 PVSetSplitPresentationActive(NO);
 // r601：先撤保活，再释放场景，避免断言泄漏把 App 钉死在前台。
 PVSceneKeeperEndKeepingPair();
 self.sessionA.failureHandler=nil;self.sessionB.failureHandler=nil;self.sessionA.interruptionHandler=nil;self.sessionB.interruptionHandler=nil;
 [self.sessionA stop];[self.sessionB stop];self.sessionA=nil;self.sessionB=nil;
 self.split.hidden=YES;[self pv_showLauncher];[self.launcher setTitle:@"⚽️" forState:UIControlStateNormal];self.launcher.accessibilityLabel=@"打开 PV 分屏设置";self.startButton.enabled=YES;
 PVSetOverlayKeyFocus(NO);[self setNeedsStatusBarAppearanceUpdate];PVLog(@"r5-pair-stop-restore-requested");
}
- (void)focusRegion:(NSInteger)region {
 if(!self.active||self.starting||region==self.focusedRegion)return;
 if(region<0||region>1)return;
 self.focusedRegion=region;
 if(region==0){[self.sessionB setFocused:NO];[self.sessionA setFocused:YES];}
 else{[self.sessionA setFocused:NO];[self.sessionB setFocused:YES];}
 [self updateKeyboardTargets];
}
- (void)cancelDividerDrag {
 // Invalidate before external UIKit/scene calls; old ticks cannot drain new work.
 self.dividerDragSerial++;self.dividerDragActive=NO;self.dividerDragDirty=NO;
 self.dividerNextApplyAt=0;self.dividerLastApplyAt=0;
 CADisplayLink *link=self.dividerDisplayLink;self.dividerDisplayLink=nil;[link invalidate];
 self.dividerSessionA=nil;self.dividerSessionB=nil;
}
- (BOOL)dividerDragValidForSerial:(NSUInteger)serial {
 NSUInteger generation=_generation;PVSplitSession *sessionA=_sessionA,*sessionB=_sessionB;
 BOOL valid=self.dividerDragActive&&self.dividerDragSerial==serial&&self.dividerDragGeneration==self.generation&&
  self.active&&!self.starting&&!self.initialStartAbortRequested&&!self.suspendedByHome&&
  !self.systemInterruptionPending&&!self.systemOverlaySuspended&&!self.systemResumeInProgress&&
  !self.keyboardViewportTransitioning&&!self.keyboardFullScreen&&self.view.window&&!self.view.window.hidden&&
  self.view.window==self.dividerDragWindow&&CGRectEqualToRect(self.dividerDragBounds,self.split.bounds)&&
  CGRectEqualToRect(self.dividerDragViewBounds,self.view.bounds)&&
  self.sessionA&&self.sessionB&&self.sessionA==self.dividerSessionA&&self.sessionB==self.dividerSessionB&&
  self.sessionA.attached&&self.sessionB.attached&&
  self.dividerDragOrientation==[self viewportOrientation]&&UIApplication.sharedApplication.protectedDataAvailable&&
  !PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive()&&
  [sessionA isInteractiveViewportEligible]&&[sessionB isInteractiveViewportEligible];
 // Recheck pure local identity AFTER any potentially reentrant external getter.
 return valid&&_dividerDragActive&&_dividerDragSerial==serial&&_generation==generation&&_sessionA==sessionA&&_sessionB==sessionB;
}
- (BOOL)dividerDragIdentityValidForSerial:(NSUInteger)serial {
 // Cheap post-reentry fence only. Native activity/lock eligibility is checked
 // once by each session immediately before its own claimed scene commit.
 NSUInteger generation=_generation;PVSplitSession *sessionA=_sessionA,*sessionB=_sessionB;
 BOOL valid=_dividerDragActive&&_dividerDragSerial==serial&&_dividerDragGeneration==generation&&
  self.active&&!self.starting&&!self.initialStartAbortRequested&&!self.suspendedByHome&&
  !self.systemInterruptionPending&&!self.systemOverlaySuspended&&!self.systemResumeInProgress&&
  !self.keyboardViewportTransitioning&&!self.keyboardFullScreen&&self.view.window&&!self.view.window.hidden&&
  self.view.window==self.dividerDragWindow&&CGRectEqualToRect(self.dividerDragBounds,self.split.bounds)&&
  CGRectEqualToRect(self.dividerDragViewBounds,self.view.bounds)&&sessionA&&sessionB&&
  sessionA==self.dividerSessionA&&sessionB==self.dividerSessionB&&sessionA.attached&&sessionB.attached&&
  self.dividerDragOrientation==[self viewportOrientation];
 return valid&&_dividerDragActive&&_dividerDragSerial==serial&&_generation==generation&&
  _sessionA==sessionA&&_sessionB==sessionB;
}
- (BOOL)applyPendingDividerRatioForSerial:(NSUInteger)serial final:(BOOL)final {
 // Every caller passes dividerDragValidForSerial immediately before entering.
 // Avoid repeating both expensive native-activity probes in this hot path.
 if(![self dividerDragIdentityValidForSerial:serial])return NO;
 if(!self.dividerDragDirty&&!final)return YES;
 // Take the latest input and clear dirty BEFORE any reentrant external call.
 CGFloat ratio=self.pendingDragRatio;self.dividerDragDirty=NO;
 CFTimeInterval began=NSProcessInfo.processInfo.systemUptime;
 PVSplitSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 // Retire any prior async generations before layout can reenter cancellation.
 [sessionA claimPendingInteractiveViewportGeometry];[sessionB claimPendingInteractiveViewportGeometry];
 __weak typeof(self) weakSelf=self;
 __weak PVSplitSession *expectedA=sessionA,*expectedB=sessionB;
 NSUInteger generation=_generation;
 BOOL (^layoutGuard)(void)=^BOOL{
  typeof(self) owner=weakSelf;
  // Pure local ownership only: no eligibility getter can reenter while tagging.
  return owner&&owner->_dividerDragActive&&owner->_dividerDragSerial==serial&&owner->_generation==generation&&owner->_sessionA==expectedA&&owner->_sessionB==expectedB;
 };
 id scopeA=[sessionA beginInteractiveViewportGeometryScope:layoutGuard];
 id scopeB=[sessionB beginInteractiveViewportGeometryScope:layoutGuard];
 @try{
  self.ratio=ratio;self.dividerAppliedTicks++;
  [UIView performWithoutAnimation:^{[self.view setNeedsLayout];[self.view layoutIfNeeded];}];
  // Never claim a newer drag's pending work after layout reentered a new owner.
  if(_dividerDragSerial!=serial||_dividerDragGeneration!=_generation||_sessionA!=sessionA||_sessionB!=sessionB)return NO;
  // IVAR-ONLY dual claims precede every eligibility/scene call.
  PVViewportGeometryTicket ticketA=[sessionA claimPendingInteractiveViewportGeometryForScope:scopeA];
  PVViewportGeometryTicket ticketB=[sessionB claimPendingInteractiveViewportGeometryForScope:scopeB];
  // Preserve the full pair eligibility gate after layout reentry and before A.
  if(![self dividerDragValidForSerial:serial])return NO;
  if(![sessionA commitClaimedInteractiveViewportGeometry:ticketA final:final])return NO;
  // Session A performed its full activity/lock gate and may have reentered;
  // keep only the local owner fence here, then let B perform its own full gate.
  if(![self dividerDragIdentityValidForSerial:serial])return NO;
  if(![sessionB commitClaimedInteractiveViewportGeometry:ticketB final:final])return NO;
  if(![self dividerDragIdentityValidForSerial:serial])return NO;
  self.dividerMaximumTickMs=MAX(self.dividerMaximumTickMs,(NSProcessInfo.processInfo.systemUptime-began)*1000.0);
  return YES;
 }@finally{
  // Scope covers A/B scene reentry too. Cleanup is tag-only, never a remote wait.
  [sessionA endInteractiveViewportGeometryScope:scopeA];[sessionB endInteractiveViewportGeometryScope:scopeB];
 }
}
- (void)dividerFrameTick:(CADisplayLink *)link {
 if(link!=self.dividerDisplayLink)return;
 NSUInteger serial=self.dividerDragSerial;
 if(![self dividerDragValidForSerial:serial]){if(self.dividerDragSerial==serial)[self cancelDividerDrag];return;}
 if(!self.dividerDragDirty){link.paused=YES;return;}
 // A pause/wake or another FPS hook may deliver 120Hz callbacks despite the
 // requested rate. Keep the newest dirty target; NEVER catch up missed ticks.
 CFTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(_dividerDragSerial!=serial||_dividerDisplayLink!=link||!_dividerDragActive)return;
 if(!PVR560DividerTickDue(now,self.dividerNextApplyAt)){self.dividerRateLimitedTicks++;return;}
 if(self.dividerLastApplyAt>0)self.dividerMinimumApplyIntervalMs=MIN(self.dividerMinimumApplyIntervalMs,(now-self.dividerLastApplyAt)*1000.0);
 // Reserve before layout/scene reentry. Old callbacks never write clocks later.
 self.dividerLastApplyAt=now;self.dividerNextApplyAt=now+1.0/60.0;
 if(![self applyPendingDividerRatioForSerial:serial final:NO]){
  if(self.dividerDragSerial==serial)[self cancelDividerDrag];return;
 }
 if(self.dividerDisplayLink==link&&!self.dividerDragDirty)link.paused=YES;
}
- (void)dragDivider:(UIPanGestureRecognizer *)gesture {
 UIGestureRecognizerState state=gesture.state;
 // Cancelled/Failed may follow rotation or Home: discard the obsolete space.
 if(state==UIGestureRecognizerStateCancelled||state==UIGestureRecognizerStateFailed){[self cancelDividerDrag];return;}
 if(state!=UIGestureRecognizerStateBegan&&state!=UIGestureRecognizerStateChanged&&state!=UIGestureRecognizerStateEnded)return;
 if(state==UIGestureRecognizerStateBegan){
  [self cancelDividerDrag];
  self.dividerDragActive=YES;self.dividerDragGeneration=self.generation;
  self.dividerSessionA=self.sessionA;self.dividerSessionB=self.sessionB;
  self.dividerDragWindow=self.view.window;self.dividerDragBounds=self.split.bounds;self.dividerDragViewBounds=self.view.bounds;self.dividerDragOrientation=[self viewportOrientation];
  self.dividerInputSamples=0;self.dividerAppliedTicks=0;self.dividerMaximumTickMs=0;
  self.dividerNextApplyAt=0;self.dividerLastApplyAt=0;self.dividerMinimumApplyIntervalMs=INFINITY;self.dividerRateLimitedTicks=0;
  self.dividerStartedAt=NSProcessInfo.processInfo.systemUptime;
 }
 NSUInteger serial=self.dividerDragSerial;
 if(![self dividerDragValidForSerial:serial]){if(self.dividerDragSerial==serial)[self cancelDividerDrag];return;}
 if(self.swapCoverA||self.swapCoverB)[self clearSwapCovers];
 if(![self dividerDragValidForSerial:serial])return;
 BOOL landscape=CGRectGetWidth(self.dividerDragViewBounds)>CGRectGetHeight(self.dividerDragViewBounds);
 CGPoint point=[gesture locationInView:self.split];CGFloat extent=landscape?CGRectGetWidth(self.dividerDragBounds):CGRectGetHeight(self.dividerDragBounds);
 if(_dividerDragSerial!=serial||!_dividerDragActive)return;
 // Reject invalid coordinates instead of manufacturing a boundary ratio.
 if(!isfinite(point.x)||!isfinite(point.y)||!isfinite(extent)||extent<=12){[self cancelDividerDrag];return;}
 self.pendingDragRatio=MIN(0.80,MAX(0.20,((landscape?point.x:point.y)-6)/MAX(1,extent-12)));
 // Always drain the first target (including inherited pending native work).
 // Thereafter stationary/clamped input needs no new local layout. Preserve any
 // already dirty ticket; only the apply path may consume pending work.
 if(self.dividerAppliedTicks==0||self.pendingDragRatio!=self.ratio)self.dividerDragDirty=YES;
 self.dividerInputSamples++;
 if(state==UIGestureRecognizerStateEnded){
  // Retire the old callback first. Only an ordinary valid release drains final.
  CADisplayLink *link=self.dividerDisplayLink;self.dividerDisplayLink=nil;[link invalidate];
  NSUInteger periodicApplied=self.dividerAppliedTicks;
  BOOL submitted=[self applyPendingDividerRatioForSerial:serial final:YES];
  if(self.dividerDragSerial!=serial)return;
  PVLog([NSString stringWithFormat:@"r559-divider-finish samples=%lu applied=%lu ratio=%.6f submitted=%d maxMainMs=%.3f elapsed=%.3f pixel-ready-unverified",(unsigned long)self.dividerInputSamples,(unsigned long)self.dividerAppliedTicks,(double)self.ratio,submitted,self.dividerMaximumTickMs,NSProcessInfo.processInfo.systemUptime-self.dividerStartedAt]);
  if(_dividerDragSerial!=serial)return;
  PVLog([NSString stringWithFormat:@"r560-divider-finish rateLimited=%lu minApplyMs=%.3f periodicApplied=%lu finalBypass=1 target=%.6f pixel-ready-unverified",(unsigned long)self.dividerRateLimitedTicks,isfinite(self.dividerMinimumApplyIntervalMs)?self.dividerMinimumApplyIntervalMs:0.0,(unsigned long)periodicApplied,(double)self.pendingDragRatio]);
  if(_dividerDragSerial!=serial)return;
  [self cancelDividerDrag];return;
 }
 // Changed only stores pending ratio: no setNeedsLayout and no scene writes.
 if(!self.dividerDragDirty){self.dividerDisplayLink.paused=YES;return;}
 if(!self.dividerDisplayLink){
  PVR559DividerFrameTarget *target=[PVR559DividerFrameTarget new];target.owner=self;
  CADisplayLink *link=[CADisplayLink displayLinkWithTarget:target selector:@selector(tick:)];
  // Bound expensive App reflow to <=60Hz; this does NOT cap App/screen rendering.
  link.preferredFramesPerSecond=MIN(60,MAX(1,self.view.window.screen.maximumFramesPerSecond));
  self.dividerDisplayLink=link;[link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
 }
 self.dividerDisplayLink.paused=NO;
}
- (void)clearSwapCovers {
 NSAssert(NSThread.isMainThread,@"Swap cleanup is main-thread only");
 self.swapCoverSerial++;
 [self.swapCoverA.layer removeAllAnimations];[self.swapCoverB.layer removeAllAnimations];
 [self.swapCoverA removeFromSuperview];[self.swapCoverB removeFromSuperview];self.swapCoverA=nil;self.swapCoverB=nil;
}
- (void)stageSwapCoversForRegionA:(CGRect)frameA regionB:(CGRect)frameB serial:(NSUInteger)serial {
 NSAssert(NSThread.isMainThread,@"Swap covers are main-thread only");
 [self.swapCoverA removeFromSuperview];[self.swapCoverB removeFromSuperview];self.swapCoverA=nil;self.swapCoverB=nil;
 if(!self.sessionA||!self.sessionB||CGRectEqualToRect(frameA,frameB)||CGSizeEqualToSize(frameA.size,frameB.size))return;
 self.swapCoverA=[self.sessionA newSwapCoverView];self.swapCoverB=[self.sessionB newSwapCoverView];
 if(self.swapCoverA){self.swapCoverA.frame=frameA;self.swapCoverA.layer.cornerRadius=20;self.swapCoverA.userInteractionEnabled=YES;self.swapCoverA.autoresizingMask=UIViewAutoresizingNone;[self.split addSubview:self.swapCoverA];}
 if(self.swapCoverB){self.swapCoverB.frame=frameB;self.swapCoverB.layer.cornerRadius=20;self.swapCoverB.userInteractionEnabled=YES;self.swapCoverB.autoresizingMask=UIViewAutoresizingNone;[self.split addSubview:self.swapCoverB];}
 [self.split bringSubviewToFront:self.divider];
 PVLog([NSString stringWithFormat:@"r557-swap-covers-staged serial=%lu A=%d B=%d frameA=%@ frameB=%@",(unsigned long)serial,self.swapCoverA!=nil,self.swapCoverB!=nil,NSStringFromCGRect(frameA),NSStringFromCGRect(frameB)]);
}
- (void)animateSwapCoversToFinalFramesForSerial:(NSUInteger)serial {
 if(!self.swapCoverA&&!self.swapCoverB)return;
 __weak typeof(self) weakSelf=self;
 [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionBeginFromCurrentState animations:^{
  if(self.swapCoverA)self.swapCoverA.frame=self.regionA.frame;
  if(self.swapCoverB)self.swapCoverB.frame=self.regionB.frame;
 } completion:^(BOOL finished){
  typeof(self) owner=weakSelf;if(!owner||owner.swapCoverSerial!=serial)return;
  PVLog([NSString stringWithFormat:@"r557-swap-cover-motion-complete serial=%lu finished=%d pixel-ready-unverified",(unsigned long)serial,finished]);
  [owner settleSwapCoversForSerial:serial attempt:0];
 }];
}
- (void)settleSwapCoversForSerial:(NSUInteger)serial attempt:(NSUInteger)attempt {
 if(!NSThread.isMainThread){__weak typeof(self) weakSelf=self;dispatch_async(dispatch_get_main_queue(),^{[weakSelf settleSwapCoversForSerial:serial attempt:attempt];});return;}
 if(serial!=self.swapCoverSerial||(!self.swapCoverA&&!self.swapCoverB))return;
 if(!self.active||self.starting||self.suspendedByHome||self.systemOverlaySuspended||self.systemInterruptionPending||self.keyboardViewportTransitioning||PVSystemDeviceLocked()||PVSystemSplitInterruptionActive()){[self clearSwapCovers];return;}
 BOOL readyA=self.sessionA&&[self.sessionA viewportGeometryReadyForSwap],readyB=self.sessionB&&[self.sessionB viewportGeometryReadyForSwap];BOOL ready=readyA&&readyB;
 if(attempt==0||ready||attempt>=20||attempt%4==0)PVLog([NSString stringWithFormat:@"r557-swap-geometry-readback serial=%lu attempt=%lu elapsed=%.3f A=%d B=%d geometry=%d pixel-ready-unverified",(unsigned long)serial,(unsigned long)attempt,NSProcessInfo.processInfo.systemUptime-self.swapCoverStartedAt,readyA,readyB,ready]);
 if((ready&&attempt>=2)||attempt>=20){
  [self.swapCoverA removeFromSuperview];[self.swapCoverB removeFromSuperview];self.swapCoverA=nil;self.swapCoverB=nil;
  PVLog([NSString stringWithFormat:@"r557-swap-covers-removed serial=%lu attempt=%lu geometry=%d pixel-ready-unverified",(unsigned long)serial,(unsigned long)attempt,ready]);
  return;
 }
 __weak typeof(self) weakSelf=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.05*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(owner)[owner settleSwapCoversForSerial:serial attempt:attempt+1];
 });
}
- (void)swapRegionsAfterDismissingMenu:(UIAlertController *)menu {
 if(!menu||!self.active||self.starting)return;
 [self invalidateMenuAction];NSUInteger serial=self.menuActionSerial,generation=self.generation;
 PVSplitSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 CFTimeInterval began=NSProcessInfo.processInfo.systemUptime;
 __weak typeof(self) weakSelf=self;__block BOOL consumed=NO;
 BOOL (^ownsTicket)(void)=^BOOL{
  typeof(self) owner=weakSelf;
  return owner&&owner.active&&!owner.starting&&owner.menuActionSerial==serial&&owner.generation==generation&&owner.sessionA==sessionA&&owner.sessionB==sessionB;
 };
 BOOL (^valid)(void)=^BOOL{
  typeof(self) owner=weakSelf;
  return owner&&owner.active&&!owner.starting&&owner.menuActionSerial==serial&&owner.generation==generation&&
   owner.sessionA==sessionA&&owner.sessionB==sessionB&&!owner.systemOverlaySuspended&&!owner.suspendedByHome&&
   !owner.systemInterruptionPending&&!owner.systemResumeInProgress&&!owner.keyboardViewportTransitioning&&
   !PVSystemDeviceLocked()&&!PVSystemSplitInterruptionActive();
 };
 void (^applySwap)(void)=^{
  typeof(self) owner=weakSelf;
  if(consumed||!ownsTicket()||owner.presentedViewController||menu.presentingViewController)return;
  consumed=YES;owner.keyboardSuspended=NO;PVSetOverlayKeyFocus(NO);
  // Dismissal owns its input cleanup even if rotation cancels the swap.
  // Returning key focus is external/reentrant; never touch a replaced pair.
  if(!valid()){
   if(ownsTicket()){[owner updateKeyboardTargets];PVLog(@"r552-swap-cancelled-menu-state-restored");}
   return;
  }
  // Keep the last visible pixels over their old physical panes while both
  // native scenes absorb the unequal-size viewport change. This is a bounded
  // transition cover, not a claim that remote pixels are frame-synchronized.
  CGRect oldFrameA=owner.regionA.frame,oldFrameB=owner.regionB.frame;
  NSUInteger swapSerial=++owner.swapCoverSerial;owner.swapCoverStartedAt=NSProcessInfo.processInfo.systemUptime;
  PVLog([NSString stringWithFormat:@"r557-swap-begin serial=%lu uptime=%.3f orientation=%ld device=%ld oldA=%@ oldB=%@ ratio=%.2f",(unsigned long)swapSerial,owner.swapCoverStartedAt,(long)[owner viewportOrientation],(long)UIDevice.currentDevice.orientation,NSStringFromCGRect(oldFrameA),NSStringFromCGRect(oldFrameB),(double)owner.ratio]);
  [owner stageSwapCoversForRegionA:oldFrameA regionB:oldFrameB serial:swapSerial];
  if(!valid()||owner.swapCoverSerial!=swapSerial){if(owner.swapCoverSerial==swapSerial)[owner clearSwapCovers];return;}
  [CATransaction begin];[CATransaction setDisableActions:YES];
  [CATransaction setCompletionBlock:^{typeof(owner) current=weakSelf;if(current&&current.swapCoverSerial==swapSerial)PVLog([NSString stringWithFormat:@"r557-swap-local-transaction-complete serial=%lu elapsed=%.3f",(unsigned long)swapSerial,NSProcessInfo.processInfo.systemUptime-current.swapCoverStartedAt]);}];
  [UIView performWithoutAnimation:^{
   owner.swapped=!owner.swapped;owner.keyboardSuspended=NO;
   [owner.view setNeedsLayout];[owner.view layoutIfNeeded];
  }];
  BOOL flushedA=NO,flushedB=NO;
  if(valid())flushedA=[sessionA flushPendingViewportGeometry];
  if(valid())flushedB=[sessionB flushPendingViewportGeometry];
  [CATransaction commit];
  // This is submission order, NOT proof of the apps' first rendered frame.
  PVLog([NSString stringWithFormat:@"r552-swap-display-submitted A=%d B=%d pixel-ready-unverified",flushedA,flushedB]);
  PVLog([NSString stringWithFormat:@"r557-swap-scenes-submitted serial=%lu A=%d B=%d elapsed=%.3f pixel-ready-unverified",(unsigned long)swapSerial,flushedA,flushedB,NSProcessInfo.processInfo.systemUptime-owner.swapCoverStartedAt]);
  PVLog([NSString stringWithFormat:@"r548-swap-scheduled menu_ms=%.1f ratio=%.2f",(NSProcessInfo.processInfo.systemUptime-began)*1000.0,(double)owner.ratio]);
  if(owner.swapCoverA||owner.swapCoverB)[owner animateSwapCoversToFinalFramesForSerial:swapSerial];
 };
 dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) owner=weakSelf;if(!ownsTicket())return;
  UIViewController *presented=owner.presentedViewController;
  if(presented&&presented!=menu)return;
  if(presented==menu&&menu.isBeingDismissed){
   id<UIViewControllerTransitionCoordinator> transition=menu.transitionCoordinator;
   if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){
    // Coordinator completion can precede presentation-link teardown.
    if(!context.isCancelled)dispatch_async(dispatch_get_main_queue(),applySwap);
   }])return;
  }
  if(presented==menu){[owner dismissViewControllerAnimated:YES completion:applySwap];return;}
  applySwap();
 });
}
- (void)showSplitMenu {
 if(!self.active||self.presentedViewController||self.swapCoverA||self.swapCoverB)return;
 [self invalidateMenuAction];
 self.keyboardSuspended=YES;[self updateKeyboardTargets];PVSetOverlayKeyFocus(YES);
 UIAlertController *menu=[UIAlertController alertControllerWithTitle:@"PV 分屏" message:@"拖动分隔条调节区域大小" preferredStyle:UIAlertControllerStyleActionSheet];
 __weak typeof(self) weakSelf=self;__weak UIAlertController *weakMenu=menu;
 [menu addAction:[UIAlertAction actionWithTitle:@"交换两个区域" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  typeof(self) owner=weakSelf;UIAlertController *source=weakMenu;
  if(owner&&source)[owner swapRegionsAfterDismissingMenu:source];
 }]];
 [menu addAction:[UIAlertAction actionWithTitle:@"恢复 1:1" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){typeof(self) owner=weakSelf;if(!owner)return;[owner invalidateMenuAction];PVSetOverlayKeyFocus(NO);owner.ratio=0.5;[owner.view setNeedsLayout];[owner.view layoutIfNeeded];[owner resumeKeyboardPlacement];}]];
 [menu addAction:[UIAlertAction actionWithTitle:@"重新选择应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){typeof(self) owner=weakSelf;UIAlertController *source=weakMenu;if(owner&&source)[owner reselectApplicationsFromSplitFromMenu:source];}]];
 [menu addAction:[UIAlertAction actionWithTitle:@"退出分屏" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){PVSetOverlayKeyFocus(NO);[weakSelf closePanel];}]];
 [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){typeof(self) owner=weakSelf;if(owner)[owner invalidateMenuAction];PVSetOverlayKeyFocus(NO);[weakSelf resumeKeyboardPlacement];}]];
 menu.popoverPresentationController.sourceView=self.divider;menu.popoverPresentationController.sourceRect=self.divider.bounds;
 [self presentViewController:menu animated:YES completion:nil];
}
- (BOOL)prefersStatusBarHidden {return self.active;}
- (BOOL)shouldAutorotate {return YES;}
@end
