// Handoff2: restore native bottom-Dock compositing order for a side App close.
// Evidence: side session #1 root [host, old context, reparent]; bottom #4
// the transition is below the old context via the host. Finder and Trash have
// no full-screen portal and are excluded. No view/preview size or curve change.
#pragma once
#include "DMSideHandoffOrderRule.h"
static __weak UIView *DMHOIcon, *DMHORoot, *DMHOOld;
static CFTimeInterval DMHOStart;
static NSUInteger DMHOSession;
static int DMHOSide;
static BOOL DMHOArmed, DMHOBusy;
static NSString *DMHOClass(id v){return v?NSStringFromClass([v class]):@"";}
static UIView *DMHOOnlyChild(UIView *p, NSString *cls){
    UIView *found=nil;
    for(UIView *v in p.subviews)if([DMHOClass(v) isEqualToString:cls]){
        if(found)return nil;found=v;
    }
    return found;
}
static CALayer *DMHOPortalSource(CALayer *l){
    SEL sel=NSSelectorFromString(@"sourceLayer");
    Method m=l?class_getInstanceMethod(object_getClass(l),sel):NULL;
    if(!m || method_getNumberOfArguments(m)!=2)return nil;
    char ret[8]={0};method_getReturnType(m,ret,sizeof(ret));
    if(ret[0]!='@')return nil;
    id source=((id(*)(id,SEL))objc_msgSend)(l,sel);
    return [source isKindOfClass:CALayer.class]?source:nil;
}
static void DMHOTry(NSString *where){
    if(!DMHOArmed||DMHOBusy||!NSThread.isMainThread)return;
    UIView *root=DMHORoot,*icon=DMHOIcon,*old=DMHOOld;
    double elapsed=CACurrentMediaTime()-DMHOStart;
    if(!root||!icon||!old||old.superview!=root||!root.window||root.window!=icon.window||
       root!=gDockSideRoot.viewIfLoaded||gDockSideApplied!=DMHOSide||!DMDockSideInHost(icon)||elapsed>.050)return;
    UIView *reparent=DMHOOnlyChild(root,@"_UIContextMenuReparentingContainerView");
    UIView *transition=DMHOOnlyChild(reparent,@"_UIContextMenuPlatterTransitionView");
    UIView *portal=DMHOOnlyChild(old,@"_UIPortalView");
    if(!reparent||!transition||!portal||![DMHOClass(portal.layer) isEqualToString:@"CAPortalLayer"]||
       DMHOPortalSource(portal.layer)!=transition.layer)return;
    if(old.hidden || reparent.hidden || old.window!=root.window || reparent.window!=root.window ||
       fabs(old.layer.zPosition-reparent.layer.zPosition)>.001 ||
       !CGRectEqualToRect(old.frame,reparent.frame))return;
    NSArray<UIView *> *siblings=root.subviews;
    NSInteger o=(NSInteger)[siblings indexOfObjectIdenticalTo:old], r=(NSInteger)[siblings indexOfObjectIdenticalTo:reparent];
    NSInteger h=(NSInteger)[siblings indexOfObjectIdenticalTo:gDockSideHost];
    if(!DMHOShouldOrder(DMHOSide,1,1,h,o,r))return;
    // UIKit changes only relative subview order, exactly like the normal bottom
    // arrangement: host, reparent/transition, old context/portal.
    DMHOArmed=NO;DMHOBusy=YES;
    (void)where;
    @try { [root insertSubview:reparent belowSubview:old]; }
    @catch(NSException *e){}
    @finally {DMHOBusy=NO;}
}
static void DMHOArm(UIView *icon,UIView *root){
    if(!NSThread.isMainThread || !icon.window || !root || root.window!=icon.window ||
       (gDockSideApplied!=MSBDDockLeft && gDockSideApplied!=MSBDDockRight))return;
    UIView *old=DMHOOnlyChild(root,@"_UIContextMenuContainerView");
    if(!old || !DMHOOnlyChild(old,@"_UIContextMenuPlatterTransitionView"))return;
    DMHOStart=CACurrentMediaTime();DMHOSide=gDockSideApplied;DMHOIcon=icon;DMHORoot=root;DMHOOld=old;DMHOArmed=YES;
    NSUInteger ticket=++DMHOSession;
    // Root's existing layout callback runs in the first display interval in all
    // three side control sessions. One main-queue check covers alternate order.
    dispatch_async(dispatch_get_main_queue(),^{if(ticket==DMHOSession)@try{DMHOTry(@"queue");}@catch(NSException *e){}});
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.055*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(ticket==DMHOSession && DMHOArmed){DMHOArmed=NO;}
    });
}
