// EdgeCenter1: bounded experiment on the verified right-open and left-close
// width-settling mismatch. The native view, size, animation keys, timing,
// alpha, source and Handoff2 order remain untouched. A unique short additive
// horizontal translation on the clipping subtree removes only its measured
// relative centering error. No model geometry writes; expires automatically.
#pragma once
#include "DMSideEdgeCenterRule.h"
static __weak UIView *DMECRoot,*DMECIcon,*DMECPic;
static __weak CALayer *DMECActive;
static CADisplayLink *DMECLink;
static CFTimeInterval DMECStart;
static int DMECSide;
static BOOL DMECOpen;
static NSUInteger DMECSession,DMECFrame;
static NSString *const DMECKey=@"msbd.side.edgecenter1";
static void DMECFinish(void){
    [DMECLink invalidate];DMECLink=nil;
    [DMECActive removeAnimationForKey:DMECKey];DMECActive=nil;

}
static BOOL DMECTransformAnim(CAAnimation *a){
    if([a isKindOfClass:CAAnimationGroup.class]){
        for(CAAnimation *sub in ((CAAnimationGroup*)a).animations)if(DMECTransformAnim(sub))return YES;
    }
    if([a isKindOfClass:CAPropertyAnimation.class]){
        NSString *k=((CAPropertyAnimation*)a).keyPath;
        if(!k||[k hasPrefix:@"transform"])return YES;
    }
    return NO;
}
static BOOL DMECNoOtherTransform(CALayer *l){
    for(NSString *k in l.animationKeys)if(![k isEqualToString:DMECKey]&&DMECTransformAnim([l animationForKey:k]))return NO;
    return YES;
}
static BOOL DMECIdentityLinear(CATransform3D t){
    t.m41=0; // our additive animation is the only permitted x translation
    return CATransform3DIsIdentity(t);
}
static CALayer *DMECFindPortal(UIView *root,UIView *pic){
    NSMutableArray<UIView*>*q=[NSMutableArray arrayWithArray:root.subviews];
    NSMutableSet<NSValue*>*seen=[NSMutableSet set]; CALayer *found=nil;
    NSUInteger n=0;
    while(q.count&&n++<180){
        UIView *v=q.firstObject;[q removeObjectAtIndex:0];
        NSValue *k=[NSValue valueWithNonretainedObject:v];if([seen containsObject:k])continue;[seen addObject:k];
        if(v==gDockSideHost || v.hidden)continue;
        NSString *cls=DMHOClass(v);
        if([cls isEqualToString:@"_UIContextMenuView"]||[cls hasPrefix:@"UICollection"])continue;
        if([cls isEqualToString:@"_UIPortalView"]&&[DMHOClass(v.layer)isEqualToString:@"CAPortalLayer"]){
            CALayer *src=DMHOPortalSource(v.layer);
            UIView *owner=[src.delegate isKindOfClass:UIView.class]?(UIView *)src.delegate:nil;
            if(src==pic.layer){
                if(found&&found!=v.layer)return nil;
                found=v.layer;
            }else if([DMHOClass(owner)isEqualToString:@"_UIContextMenuPlatterTransitionView"]) [q addObject:owner];
        }
        [q addObjectsFromArray:v.subviews];
    }
    return found;
}
static void DMECClear(void){[DMECActive removeAnimationForKey:DMECKey];DMECActive=nil;}
static void DMECTick(CADisplayLink *link){
    UIView *root=DMECRoot,*icon=DMECIcon,*pic=DMECPic;
    if(!root||!icon||!pic||!root.window||root.window!=icon.window||
       gDockSideRoot.viewIfLoaded!=root||gDockSideApplied!=DMECSide||!DMDockSideInHost(icon)){
        DMECFinish();return;
    }
    CALayer *p=DMECFindPortal(root,pic),*t=p.superlayer,*c=t.superlayer,*m=c.superlayer;
    if(!p||![DMHOClass(t.delegate)isEqualToString:@"_UIPlatterTransformView"]||
       ![DMHOClass(c.delegate)isEqualToString:@"_UIPlatterClippingView"]||
       ![DMHOClass(m.delegate)isEqualToString:@"_UIMorphingPlatterView"]){DMECClear();return;}
    if(!CATransform3DIsIdentity(c.transform)||!DMECNoOtherTransform(c)||
       c.mask||m.mask||c.masksToBounds||m.masksToBounds){DMECClear();return;}
    CALayer *pp=p.presentationLayer,*pc=c.presentationLayer,*pm=m.presentationLayer,*pr=root.layer.presentationLayer;
    if(!pp||!pc||!pm||!pr||!DMECIdentityLinear(pc.transform)||pc.mask||pm.mask||
       pc.masksToBounds||pm.masksToBounds||pc.opacity<.99||pp.opacity<.99){DMECClear();return;}
    double fix=DMECOffset(DMECSide,DMECOpen,m.bounds.size.width,c.bounds.size.width,pm.bounds.size.width,pc.bounds.size.width);
    if(fix==0){DMECClear();return;}
    CGPoint o=[pm convertPoint:CGPointZero toLayer:pr],x=[pm convertPoint:CGPointMake(1,0) toLayer:pr],y=[pm convertPoint:CGPointMake(0,1) toLayer:pr];
    double sx=x.x-o.x,sy=y.y-o.y;
    if(!isfinite(sx+sy)||sx<.05||sx>3||sy<.05||sy>3||fabs(x.y-o.y)>1e-5||fabs(y.x-o.x)>1e-5){DMECClear();return;}
    CGRect mr=[pm convertRect:pm.bounds toLayer:pr],cr=[pc convertRect:pc.bounds toLayer:pr],rr=[pp convertRect:pp.bounds toLayer:pr];
    if(CGRectIsNull(mr)||CGRectIsNull(cr)||CGRectIsNull(rr)||!isfinite(CGRectGetMidX(mr)+CGRectGetMidX(cr)+CGRectGetMidX(rr))||
       fabs(CGRectGetMinX(cr)-CGRectGetMinX(mr)-pc.transform.m41*sx)>.015||
       fabs(CGRectGetMidX(cr)-CGRectGetMidX(rr))>.015||
       fabs(cr.size.width-rr.size.width)>.015){DMECClear();return;}
    if(DMECActive!=c)DMECClear();
    DMECActive=c;
    // Constant, additive subpixel correction; no change to the original
    // animations or model transform. Short lifetime is a fail-safe for interruption.
    CABasicAnimation *a=[CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    a.additive=YES;a.fromValue=@(fix);a.toValue=@(fix);
    a.duration=fmin(.075,fmax(.03,link.duration*3.));
    a.removedOnCompletion=YES;
    [c addAnimation:a forKey:DMECKey];

}
__attribute__((visibility("hidden")))
@interface DMECSampler:NSObject
-(void)tick:(CADisplayLink*)link;
@end
@implementation DMECSampler
-(void)tick:(CADisplayLink*)link{
    if(link!=DMECLink)return;
    DMECFrame++;
    @try{ DMECTick(link); }@catch(NSException *e){DMECFinish();return;}
    if(DMECFrame>=90||CACurrentMediaTime()-DMECStart>1.1)DMECFinish();
}
@end
static void DMECArmImpl(UIView *icon,UIView *root,UIView *pic,BOOL highlighted,BOOL folder){
    DMECFinish();
    int side=gDockSideApplied;
    if(!((side==MSBDDockRight&&highlighted)||(side==MSBDDockLeft&&!highlighted)))return;
    if(!root||!icon||!pic||!icon.window||root.window!=icon.window||
       ![DMHOClass(icon.window)isEqualToString:@"SBFloatingDockWindow"]||
       (!folder&&![DMHOClass(pic)isEqualToString:@"SBIconImageView"]))return;
    DMECRoot=root;DMECIcon=icon;DMECPic=pic;DMECSide=side;DMECOpen=highlighted;
    DMECFrame=0;DMECStart=CACurrentMediaTime();DMECSession++;
    DMECLink=[CADisplayLink displayLinkWithTarget:[DMECSampler new] selector:@selector(tick:)];
    [DMECLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    NSUInteger ticket=DMECSession;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(ticket==DMECSession&&DMECLink)DMECFinish();});
}

static void DMECArm(UIView *icon,UIView *root,UIView *pic,BOOL highlighted){DMECArmImpl(icon,root,pic,highlighted,NO);}
static void DMECArmFolder(UIView *icon,UIView *root,UIView *pic,BOOL highlighted){DMECArmImpl(icon,root,pic,highlighted,YES);}
