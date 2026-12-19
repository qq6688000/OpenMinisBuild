#import "PVKeyboardPlacement.h"
#import "PVSplitController.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

@interface PVKeyboardPositionLease : NSObject
@property(nonatomic,weak) UIView *parent;
@property(nonatomic,weak) UIView *presentation;
@property(nonatomic) CGPoint originalCenter;
@property(nonatomic) CGPoint appliedCenter;
@property(nonatomic) BOOL applied;
@property(nonatomic) CGFloat lastLoggedShift;
@property(nonatomic) BOOL logged;
@end
@implementation PVKeyboardPositionLease
@end

@interface PVKeyboardRegion : NSObject
@property(nonatomic,weak) UIView *presentation;
@property(nonatomic,weak) UIView *sourceRegion;
@property(nonatomic,weak) id sourceScene;
@property(nonatomic,strong) NSMapTable<UIView *,PVKeyboardPositionLease *> *leases;
@end
@implementation PVKeyboardRegion
@end

static NSMapTable<UIView *,PVKeyboardRegion *> *PVKeyboardRegions;
// R5.21: keyboard-visibility evidence. Every branch that keeps the native keyboard
// host invisible logs (throttled) so the on-device break point is provable.
static NSMutableDictionary<NSString *,NSNumber *> *PVKLogStamps;
static void PVKLog(NSString *key,NSString *message) {
 if(!PVKLogStamps)PVKLogStamps=[NSMutableDictionary new];
 NSTimeInterval now=NSDate.date.timeIntervalSince1970;
 if([PVKLogStamps[key] doubleValue]>now-2.0)return;
 PVKLogStamps[key]=@(now);
 PVLog(message);
}
static BOOL PVPointNear(CGPoint a,CGPoint b) {return fabs(a.x-b.x)<0.25&&fabs(a.y-b.y)<0.25;}
static BOOL PVFiniteRect(CGRect r) {return isfinite(r.origin.x)&&isfinite(r.origin.y)&&isfinite(r.size.width)&&isfinite(r.size.height)&&r.size.width>0&&r.size.height>0;}
static BOOL PVIsKeyboardHost(UIView *host) {
 Class cls=NSClassFromString(@"_UIKeyboardLayerHostView");
 if(!cls||![host isKindOfClass:cls]||![host respondsToSelector:NSSelectorFromString(@"sceneLayer")])return NO;
 id layer=((id(*)(id,SEL))objc_msgSend)(host,NSSelectorFromString(@"sceneLayer"));
 for(NSString *name in @[@"isKeyboardLayer",@"isKeyboardProxyLayer"]){SEL sel=NSSelectorFromString(name);if([layer respondsToSelector:sel]&&((BOOL(*)(id,SEL))objc_msgSend)(layer,sel))return YES;}
 return NO;
}
static PVKeyboardRegion *PVRegionForContainer(UIView *container) {
 if(!NSThread.isMainThread||!container)return nil;
 for(UIView *presentation in PVKeyboardRegions.keyEnumerator){PVKeyboardRegion *owner=[PVKeyboardRegions objectForKey:presentation];if(owner.sourceRegion&&[container isDescendantOfView:presentation])return owner;}
 return nil;
}
static void PVRestorePosition(UIView *host,PVKeyboardPositionLease *lease) {
 if(lease.applied&&host.superview==lease.parent&&PVPointNear(host.center,lease.appliedCenter))[UIView performWithoutAnimation:^{host.center=lease.originalCenter;}];
 lease.applied=NO;
}
static void PVPlaceKeyboardHost(PVKeyboardRegion *owner,UIView *host) {
 if(!owner||!host)return;
 if(!PVIsKeyboardHost(host)){PVKLog(@"r521-place-reject-not-a-keyboard-host",[NSString stringWithFormat:@"r521-place-reject-not-a-keyboard-host %@",NSStringFromClass(host.class)]);return;}
 // R5.24: native-host placement never writes window level; the controller owns visibility.
 if(![host isDescendantOfView:owner.presentation]){PVKLog(@"r521-place-reject-outside-presentation",@"r521-place-reject-outside-presentation");return;}
 for(UIView *ancestor=host.superview;ancestor&&ancestor!=owner.presentation;ancestor=ancestor.superview)if(PVIsKeyboardHost(ancestor)){PVKLog(@"r521-place-reject-ancestor-is-host",@"r521-place-reject-ancestor-is-host");return;}
 Ivar field=class_getInstanceVariable(object_getClass(host),"_owningScene");const char *encoding=field?ivar_getTypeEncoding(field):NULL;
 if(!owner.sourceScene||!encoding||encoding[0]!='@'){PVKLog(@"r521-place-reject-scene-unreadable",@"r521-place-reject-scene-unreadable");return;}
 if(object_getIvar(host,field)!=owner.sourceScene){PVKLog(@"r521-place-reject-scene-mismatch",@"r521-place-reject-scene-mismatch");return;}
 PVKeyboardPositionLease *lease=[owner.leases objectForKey:host];if(!lease){lease=[PVKeyboardPositionLease new];[owner.leases setObject:lease forKey:host];}
 BOOL ownsPlacement=lease.applied&&host.superview==lease.parent&&PVPointNear(host.center,lease.appliedCenter);
 if(lease.applied&&!ownsPlacement)lease.applied=NO; // A native/new owner moved it; never undo that move.
 UIView *region=owner.sourceRegion,*parent=host.superview;
 if(!region.window||owner.presentation.window!=region.window||host.window!=region.window||!parent){PVRestorePosition(host,lease);PVKLog(@"r521-place-reject-window-detached",[NSString stringWithFormat:@"r521-place-reject-window-detached region=%d presentation=%d host=%d parent=%d",region.window?1:0,owner.presentation&&owner.presentation.window?1:0,host.window?1:0,parent?1:0]);return;}
 if(CGRectGetWidth(region.window.bounds)>CGRectGetHeight(region.window.bounds)){PVRestorePosition(host,lease);PVKLog(@"r521-place-reject-landscape",@"r521-place-reject-landscape");return;}
 CGPoint base=ownsPlacement?lease.originalCenter:host.center;
 CGRect bounds=region.bounds,source=[host convertRect:host.bounds toView:region];
 // R5.33: measure the natural rect mathematically. A diagnostic/lease refresh
 // must not restore then reapply the same center during the keyboard animation.
 if(ownsPlacement){CGPoint a=[parent convertPoint:host.center toView:region],b=[parent convertPoint:base toView:region];source=CGRectOffset(source,b.x-a.x,b.y-a.y);}
 if(!PVFiniteRect(bounds)||!PVFiniteRect(source)){PVRestorePosition(host,lease);PVKLog(@"r521-place-reject-invalid-rect",[NSString stringWithFormat:@"r521-place-reject-invalid-rect bounds=%@ source=%@",NSStringFromCGRect(bounds),NSStringFromCGRect(source)]);return;}
 // R5.51: align the BOTTOM of the proxy canvas, not its (transparent) top.
 // Never pull a fully offscreen/hidden host back into a pane.
 CGFloat overflow=CGRectGetMaxY(source)-CGRectGetMaxY(bounds);
 BOOL fullyOutside=CGRectGetMinY(source)>=CGRectGetMaxY(bounds)-1;
 CGFloat shift=(!fullyOutside&&overflow>0)?-overflow:0;
 if(!isfinite(shift)||fabs(shift)<0.5){PVRestorePosition(host,lease);PVKLog(@"r521-place-reject-zero-shift",[NSString stringWithFormat:@"r521-place-reject-zero-shift overflow=%.1f shift=%.1f source=%@ bounds=%@",(double)overflow,(double)shift,NSStringFromCGRect(source),NSStringFromCGRect(bounds)]);return;}
 CGPoint p0=[region convertPoint:CGPointZero toView:parent],p1=[region convertPoint:CGPointMake(0,shift) toView:parent];
 CGPoint target=CGPointMake(base.x+p1.x-p0.x,base.y+p1.y-p0.y);
 if(!isfinite(target.x)||!isfinite(target.y)){PVRestorePosition(host,lease);return;}
 lease.parent=parent;lease.presentation=owner.presentation;lease.originalCenter=base;lease.appliedCenter=target;
 if(!PVPointNear(host.center,target))[UIView performWithoutAnimation:^{host.center=target;}];lease.applied=YES;
 CGRect placed=[host convertRect:host.bounds toView:region];
 if(!PVFiniteRect(placed)||fabs(CGRectGetMaxY(placed)-CGRectGetMaxY(bounds))>1.5){PVRestorePosition(host,lease);PVLog(@"r56-keyboard-inplace-readback-mismatch-restored");return;}
 if(!lease.logged||fabs(lease.lastLoggedShift-shift)>0.5){lease.logged=YES;lease.lastLoggedShift=shift;PVLog([NSString stringWithFormat:@"r551-keyboard-host-bottom-aligned dy=%.1f source=%@ placed=%@ region=%@ input-runtime-unverified",(double)shift,NSStringFromCGRect(source),NSStringFromCGRect(placed),NSStringFromCGRect(bounds)]);}
}
static void PVVisitKeyboardHosts(PVKeyboardRegion *owner,UIView *root,NSUInteger depth,NSUInteger *budget) {
 if(!root||depth>12||!*budget)return;(*budget)--;
 if(PVIsKeyboardHost(root)){PVKLog(@"r521-place-found-keyboard-host",[NSString stringWithFormat:@"r521-place-found-keyboard-host %@ depth=%lu parent=%@",NSStringFromClass(root.class),(unsigned long)depth,NSStringFromClass(root.superview.class)]);PVPlaceKeyboardHost(owner,root);return;}
 for(UIView *child in root.subviews)PVVisitKeyboardHosts(owner,child,depth+1,budget);
}
// R5.24: no global visibility scan from native layout hooks. A transient or hidden
// host in either presentation is not authoritative evidence that the keyboard hid.
void PVKeyboardPlacementRegister(UIView *presentation,UIView *sourceRegion,id sourceScene) {
 if(!NSThread.isMainThread||!presentation||!sourceRegion||!sourceScene)return;
 if(!PVKeyboardRegions)PVKeyboardRegions=[NSMapTable weakToStrongObjectsMapTable];PVKeyboardPlacementUnregister(presentation);
 PVKeyboardRegion *owner=[PVKeyboardRegion new];owner.presentation=presentation;owner.sourceRegion=sourceRegion;owner.sourceScene=sourceScene;owner.leases=[NSMapTable weakToStrongObjectsMapTable];[PVKeyboardRegions setObject:owner forKey:presentation];
 PVLog(@"r56-native-keyboard-parent-placement-registered");PVKeyboardPlacementRefresh(presentation);
}
// Opposite-pane relocation deliberately remains disabled; never detach a UIKit host.
void PVKeyboardPlacementConfigureOpposite(UIView *presentation,UIView *targetRegion,UIView *overlay,BOOL active) {(void)presentation;(void)targetRegion;(void)overlay;(void)active;}
void PVKeyboardPlacementRefresh(UIView *presentation) {
 if(!NSThread.isMainThread||!presentation)return;PVKeyboardRegion *owner=[PVKeyboardRegions objectForKey:presentation];if(!owner)return;NSUInteger budget=256;PVVisitKeyboardHosts(owner,presentation,0,&budget);
}
void PVKeyboardPlacementUnregister(UIView *presentation) {
 if(!NSThread.isMainThread||!presentation)return;PVKeyboardRegion *owner=[PVKeyboardRegions objectForKey:presentation];
 @try{for(UIView *host in owner.leases.keyEnumerator)PVRestorePosition(host,[owner.leases objectForKey:host]);}@catch(NSException *e){PVLog([@"r56-keyboard-restore:" stringByAppendingString:e.name]);}
 [PVKeyboardRegions removeObjectForKey:presentation];
}
void PVKeyboardPlacementWillLayout(UIView *container) {
 PVKeyboardRegion *owner=PVRegionForContainer(container);if(!owner)return;
 for(UIView *host in owner.leases.keyEnumerator)if([host isDescendantOfView:container])PVRestorePosition(host,[owner.leases objectForKey:host]);
}
void PVKeyboardPlacementDidLayout(UIView *container) {
 PVKeyboardRegion *owner=PVRegionForContainer(container);if(!owner)return;NSUInteger budget=256;PVVisitKeyboardHosts(owner,container,0,&budget);
}
void PVKeyboardPlacementWillAlign(UIView *container,UIView *host) {
 PVKeyboardRegion *owner=PVRegionForContainer(container);if(owner&&PVIsKeyboardHost(host))PVRestorePosition(host,[owner.leases objectForKey:host]);
}
void PVKeyboardPlacementDidAlign(UIView *container,UIView *host) {
 PVKeyboardRegion *owner=PVRegionForContainer(container);if(owner)PVPlaceKeyboardHost(owner,host);
}
