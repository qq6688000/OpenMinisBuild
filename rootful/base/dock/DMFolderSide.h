#pragma once
#include "DMFolderGeometry.h"
// Ordinary floating Dock folder only. Side dock is turned, but the native
// folder zoom is defined in screen-upright coordinates. Give only that
// animator an upright original parent before it creates the flying views.
// Preserve native springs, choreography, actual folder contents, completions.
static __weak UIView *DFTapIcon,*DFSourceIcon,*DFParent;
static __weak id DFLastAnimator;
static id DFActive;
static BOOL DFResolving;
static BOOL DFClosing;
static CGPoint DFTapScreen;
static int DFTapSide;
static __weak UIWindow *DFTapWindow;
static int DFSessionSide;
static BOOL DFInstalled;
static void BFDirectCleanup(id animator);
static id BF14CleanupCapture(id animator);
static void BF14CleanupRetire(id animator,id ticket);
static BOOL BFResearchBegin(id animator,BOOL preparing,BOOL closing,BOOL rapid);
static void BFResearchEnd(id animator,BOOL scope,BOOL preparing);
static BOOL BFDirectBegin(id animator,double fraction,BOOL already);
static void BFDirectEnd(id animator,BOOL scope);
static BOOL BFLaunchFadeSelectBegin(id folder,BOOL animated);
static void BFLaunchFadeSelectEnd(id result,id folder,BOOL presenting,BOOL scope);
static BOOL BFLaunchFadeAnimatorBegin(id animator);
static void BFLaunchFadeAnimatorEnd(id animator,BOOL scope);
static BOOL BFExpandedZoomPivot(UIView *v,UIView *host,UIView *parent,CALayer *layer,CGPoint raw,
    DFPoint model,DFPoint presentation,DFPoint tap,double sx,double travel,BOOL closing,DFPoint *nativeOut,DFPoint *landingOut,DFPoint *pivotOut);
static void BFZoomTraceBegin(id animator,BOOL closing,BOOL preparing);
static void BFZoomTraceEnd(id animator,BOOL preparing);
static void BFZoomTraceAnimation(CALayer *layer,CAAnimation *anim,NSString *key,BOOL corrected,BOOL before);
static void BFZoomTracePivot(CGPoint source,CGPoint raw,CGPoint wrong,CGPoint target,double scale,BOOL matched,BOOL redirected);
static NSHashTable<CALayer *> *DFMarked;
static const void *DFWrapperKey=&DFWrapperKey;
static const void *DFSourceKey=&DFSourceKey;
@interface MSBDFolderSource : NSObject
@property(nonatomic,weak) UIView *view;
@end
@implementation MSBDFolderSource
@end
static id DFGet(id o,const char *n) {
    if(!o)return nil; SEL s=sel_registerName(n);
    Method m=class_getInstanceMethod(object_getClass(o),s);
    if(!m || strcmp(method_getTypeEncoding(m)?: "", "@16@0:8"))return nil;
    return ((id(*)(id,SEL))objc_msgSend)(o,s);
}
static BOOL DFValid(UIView *v) {
    return DFInstalled && gTweakOn && NSThread.isMainThread && gDockSideApplied && gDockSideHost &&
      [v isKindOfClass:objc_getClass("SBIconView")] && v.window && v.window.screen==UIScreen.mainScreen &&
      v.window==gDockSideHost.window && DMDockSideInHost(v) && DMIsDockIcon(v) &&
      [DFGet(v,"icon") isKindOfClass:objc_getClass("SBFolderIcon")];
}
static UIView *DFUpright(UIView *v) {
    UIView *host=gDockSideHost,*parent=host.superview;
    if(!DFValid(v)||!parent||parent.window!=host.window||parent.bounds.size.width<=parent.bounds.size.height)return nil;
    // Check actual basis using coordinate-space conversions, not a guessed orientation.
    id<UICoordinateSpace> screen=parent.window.screen.coordinateSpace;
    CGPoint z=parent.bounds.origin, a=[parent convertPoint:z toCoordinateSpace:screen];
    CGPoint b=[parent convertPoint:CGPointMake(z.x+1,z.y) toCoordinateSpace:screen];
    CGPoint c=[parent convertPoint:CGPointMake(z.x,z.y+1) toCoordinateSpace:screen];
    if(hypot(b.x-a.x-1,b.y-a.y)>.05||hypot(c.x-a.x,c.y-a.y-1)>.05)return nil;
    CGSize p=parent.bounds.size,s=screen.bounds.size;
    if(fabs(p.width-s.width)>2||fabs(p.height-s.height)>2)return nil;
    return parent;
}
static UIView *DFSource(id a) {
    MSBDFolderSource *record=objc_getAssociatedObject(a,DFSourceKey);
    if(DFValid(record.view))return record.view;
    if(DFResolving)return nil; DFResolving=YES;
    UIView *v=nil;
    @try {
        v=DFGet(a,"_referenceFolderIconView");
        if(!DFValid(v))v=DFGet(a,"targetIconView");
    } @finally {DFResolving=NO;}
    return DFValid(v)?v:nil;
}
static void DFSetSource(id a,UIView *v) {
    if(!a||!DFValid(v))return;
    MSBDFolderSource *record=[MSBDFolderSource new];record.view=v;
    objc_setAssociatedObject(a,DFSourceKey,record,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static UIView *DFSelectParent(id a,id native) {
    UIView *v=DFSource(a),*p=DFUpright(v);
    if(!p||native!=gDockSideHost)return nil;
    DFSourceIcon=v;DFParent=p;DFLastAnimator=a;DFSessionSide=gDockSideApplied;
    return p;
}
static void DFNoteTap(UIView *v,UIGestureRecognizer *g) {
    if(g.state==UIGestureRecognizerStateEnded && DFValid(v)){
        DFTapIcon=v; DFTapSide=gDockSideApplied; DFTapWindow=v.window;
        DFTapScreen=LPPoint(v,NO);
        CGPoint live=LPPoint(v,YES);
        CGRect screen=v.window.screen.coordinateSpace.bounds;
        if(CGRectContainsPoint(screen,live))DFTapScreen=live;
        LPLog(@"folder-tap side=%d model=%@ visible=%@",gDockSideApplied,NSStringFromCGPoint(LPPoint(v,NO)),NSStringFromCGPoint(DFTapScreen));
    }
}
static id (*DFSelect0)(id,SEL,id,id,BOOL,BOOL);
static id DFSelect(id self,SEL sel,id presenter,id folder,BOOL presenting,BOOL animated) {
    // The native factory returns its own animator. Do not replace or retain
    // an object returned from an init family method under ARC.
    BOOL scope=BFLaunchFadeSelectBegin(folder,animated);
    id result=nil;
    @try{result=DFSelect0(self,sel,presenter,folder,presenting,animated);}
    @finally{BFLaunchFadeSelectEnd(result,folder,presenting,scope);}
    UIView *v=DFTapIcon;
    if([result isKindOfClass:objc_getClass("SBFolderIconZoomAnimator")] && DFValid(v) &&
       (DFGet(DFGet(v,"icon"),"folder")==folder || DFGet(v,"icon")==folder)) {
        DFSetSource(result,v);
        LPLog(@"folder-selected side=%d open=%d",gDockSideApplied,presenting);
    }
    return result;
}
static id (*DFDefault0)(id,SEL);
static id DFDefault(id self,SEL sel) {
    id native=DFDefault0(self,sel);
    UIView *p=DFSelectParent(self,native);
    if(p){LPLog(@"folder-container side=%d source=%@ upright=%@ bounds=%@",gDockSideApplied,NSStringFromClass([native class]),NSStringFromClass(p.class),NSStringFromCGRect(p.bounds));return p;}
    if(DFValid(DFSource(self)))LPLog(@"folder-container original=%@ side=%d",NSStringFromClass([native class]),gDockSideApplied);
    return native;
}
static id (*DFDockTarget0)(id,SEL);
static id DFDockTarget(id self,SEL sel) {
    id native=DFDockTarget0(self,sel);
    UIView *p=DFActive?DFSelectParent(DFActive,native):nil;
    if(p){LPLog(@"folder-dock-target side=%d upright=%@",gDockSideApplied,NSStringFromClass(p.class));return p;}
    return native;
}
static void (*DFPrepare0)(id,SEL);
static void DFPrepare(id self,SEL sel) {
    id prev=DFActive; UIView *v=DFSource(self); if(DFValid(v)){DFActive=self;DFSetSource(self,v);}
    BFZoomTraceBegin(self,NO,YES);
    BOOL research=BFResearchBegin(self,YES,NO,NO);
    BOOL fadeScope=BFLaunchFadeAnimatorBegin(self);
    @try{DFPrepare0(self,sel);}@finally{BFLaunchFadeAnimatorEnd(self,fadeScope);BFResearchEnd(self,research,YES);BFZoomTraceEnd(self,YES);DFActive=prev;}
}
static void (*DFPerform0)(id,SEL,double,id,double,BOOL,id);
static void DFPerform(id self,SEL sel,double fraction,id settings,double delay,BOOL already,id completion) {
    id prev=DFActive;BOOL priorClosing=DFClosing;DFClosing=fraction<.5;UIView *v=DFSource(self);
    if(DFValid(v)){DFActive=self;DFSetSource(self,v);LPLog(@"folder-perform side=%d fraction=%.3f",gDockSideApplied,fraction);}
    BFZoomTraceBegin(self,DFClosing,NO);
    BOOL research=BFResearchBegin(self,NO,DFClosing,already);
    BOOL directScope=BFDirectBegin(self,fraction,already);
    BOOL fadeScope=BFLaunchFadeAnimatorBegin(self);
    @try{DFPerform0(self,sel,fraction,settings,delay,already,completion);}
    @finally{BFDirectEnd(self,directScope);BFResearchEnd(self,research,NO);BFLaunchFadeAnimatorEnd(self,fadeScope);BFZoomTraceEnd(self,NO);DFActive=prev;DFClosing=priorClosing;}
}
static void (*DFCleanup0)(id,SEL);
static void DFCleanup(id self,SEL sel) {
    id ticket=BF14CleanupCapture(self);
    DFCleanup0(self,sel);
    BF14CleanupRetire(self,ticket);
    // The native zoom's ephemeral wrappers are removed during cleanup.
    // Restore only detached views; never alter an on-screen view here.
    for(CALayer *l in DFMarked.allObjects) if(!l.superlayer){
        NSArray *record=objc_getAssociatedObject(l,DFWrapperKey);
        if(record.count==4){
            [CATransaction begin];[CATransaction setDisableActions:YES];
            if(CATransform3DEqualToTransform(l.sublayerTransform,[record[3] CATransform3DValue]))l.sublayerTransform=CATransform3DIdentity;
            l.anchorPoint=[record[1] CGPointValue];l.position=[record[2] CGPointValue];
            [CATransaction commit];objc_setAssociatedObject(l,DFWrapperKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [DFMarked removeObject:l];
    }
}
static BOOL DFMethod(Class c,const char *s,const char *type,IMP h,IMP *o){
    Method m=c?class_getInstanceMethod(c,sel_registerName(s)):NULL;
    if(!m||strcmp(method_getTypeEncoding(m)?:"",type))return NO;
    MSHookMessageEx(c,sel_registerName(s),h,o);return YES;
}
static void DMFolderSideInstall(void) {
    if(!LPEnabled||!NSThread.isMainThread)return;
    Class c=objc_getClass("SBFolderIconZoomAnimator"),d=objc_getClass("SBFloatingDockViewController");
    // Exact ABI from user's device, not guessed symbol names.
    if(!c || !d)return;
    DFInstalled=YES;
    BOOL i=DFMethod(d,"folderPresentationController:animationControllerForTransitionWithFolder:presenting:animated:","@40@0:8@16@24B32B36",(IMP)DFSelect,(IMP *)&DFSelect0);
    BOOL g=DFMethod(c,"defaultTargetIconContainerView","@16@0:8",(IMP)DFDefault,(IMP *)&DFDefault0);
    BOOL t=DFMethod(d,"targetIconContainerView","@16@0:8",(IMP)DFDockTarget,(IMP *)&DFDockTarget0);
    BOOL p=DFMethod(c,"_prepareAnimation","v16@0:8",(IMP)DFPrepare,(IMP *)&DFPrepare0);
    BOOL a=DFMethod(c,"_performAnimationToFraction:withCentralAnimationSettings:delay:alreadyAnimating:sharedCompletion:","v52@0:8d16@24d32B40@?44",(IMP)DFPerform,(IMP *)&DFPerform0);
    BOOL c0=DFMethod(c,"_cleanupAnimation","v16@0:8",(IMP)DFCleanup,(IMP *)&DFCleanup0);
    DFMarked=[NSHashTable weakObjectsHashTable];
    LPLog(@"folder-hooks selection=%d default=%d target=%d prepare=%d perform=%d cleanup=%d",i,g,t,p,a,c0);
}
// Closing native CAMatchMove assumes source and target axes align. With
// the source inside our turned dock, its GPU translation would be wrong.
// Only if we have redirected this actual ordinary-folder transition,
// and only the exact native close match to the real source, turn off
// x/y/rotation/scale on a verified copy. Keep binding/key/cleanup.
static BOOL DFFixStockWrapper(CALayer *l,CAAnimation *a,UIView *v) {
    UIView *host=gDockSideHost,*upright=DFUpright(v);
    if(!DFValid(v))return NO;
    BOOL redirected=upright && DFParent==upright && DFSourceIcon==v && DFSessionSide==gDockSideApplied && l.superlayer==upright.layer;
    UIView *parent=redirected?upright:host;
    if(!parent||l.superlayer!=parent.layer||![l.delegate isKindOfClass:objc_getClass("SBFTouchPassThroughView")] ||
        ![a isKindOfClass:CABasicAnimation.class] || fabs(a.duration-.001)>.0001 ||
        objc_getAssociatedObject(l,DFWrapperKey) || !CATransform3DIsIdentity(l.sublayerTransform))return NO;
    CABasicAnimation *basic=(CABasicAnimation *)a;
    if(![basic.keyPath isEqualToString:@"transform.scale.x"] || ![basic.fromValue isKindOfClass:NSNumber.class])return NO;
    double scale=1+fabs([basic.fromValue doubleValue]);CGRect b=l.bounds, hb=parent.bounds;
    if(fabs(b.size.width-hb.size.width)>1||fabs(b.size.height-hb.size.height)>1||CGRectIsEmpty(b))return NO;
    CGPoint raw=l.position,ap=l.anchorPoint;
    if(hypot(raw.x-(b.origin.x+ap.x*b.size.width),raw.y-(b.origin.y+ap.y*b.size.height))>1)return NO;
    // Same native source center, measured in the same host that owns the wrapper.
    CGPoint s=[v convertPoint:LPMid(v.bounds) toView:parent];
    CGRect screen=host.window.screen.coordinateSpace.bounds;CGPoint target=LPMid(screen);
    CGPoint local=[parent convertPoint:target fromCoordinateSpace:host.window.screen.coordinateSpace];
    // folder1 moved the wrapper to the upright view. Native still computes
    // the pivot as if its final point were in the turned dock's local space,
    // then converts that old pivot to the new parent. Convert the old
    // expected wrong target as well to verify this exact error dynamically.
    CGPoint wrong=redirected?[host convertPoint:target toView:parent]:target;
    DFPoint ans, native={s.x,s.y}, landing=native;
    BOOL oldMatch=DFCorrectPivot(native,(DFPoint){raw.x,raw.y},(DFPoint){wrong.x,wrong.y},(DFPoint){local.x,local.y},scale,&ans);
    BFZoomTracePivot(s,raw,wrong,local,scale,oldMatch,redirected);
    if(redirected){
        CGPoint ps=LPPoint(v,YES),tp=CGPointMake(NAN,NAN);
        if(isfinite(ps.x)&&isfinite(ps.y))ps=[parent convertPoint:ps fromCoordinateSpace:host.window.screen.coordinateSpace];
        if(DFTapIcon==v&&DFTapSide==gDockSideApplied&&DFTapWindow==v.window&&isfinite(DFTapScreen.x)&&isfinite(DFTapScreen.y))
            tp=[parent convertPoint:DFTapScreen fromCoordinateSpace:host.window.screen.coordinateSpace];
        double maxTravel=3*MAX(v.bounds.size.width,v.bounds.size.height);
        DFPoint n2,l2,a2;
        BOOL expanded=BFExpandedZoomPivot(v,host,parent,l,raw,native,(DFPoint){ps.x,ps.y},(DFPoint){tp.x,tp.y},scale,maxTravel,DFClosing,&n2,&l2,&a2);
        BOOL moving=expanded || DFCorrectMovingPivot(native,(DFPoint){ps.x,ps.y},(DFPoint){tp.x,tp.y},(DFPoint){raw.x,raw.y},
            (DFPoint){wrong.x,wrong.y},(DFPoint){local.x,local.y},scale,gDockSideApplied,hb.size.width,maxTravel,DFClosing,&n2,&l2,&a2);
        if(moving&&(expanded||!oldMatch||!DFNear(n2,l2,.01))){native=n2;landing=l2;ans=a2;}
        else if(!oldMatch){
            LPLog(@"folder-pivot skipped side=%d close=%d model=%@ live=%@ tap=%@ raw=%@ scale=%.4f travel=%.2f",gDockSideApplied,DFClosing,NSStringFromCGPoint(s),NSStringFromCGPoint(ps),NSStringFromCGPoint(tp),NSStringFromCGPoint(raw),scale,maxTravel);
            return NO;
        }
        if(!DFClosing&&DFVisibleSide(native,gDockSideApplied,hb.size.width,maxTravel)){
            // Also remember the validated native open endpoint in case the
            // tap gesture was not the entry point (mouse, keyboard, etc.).
            DFTapIcon=v;DFTapSide=gDockSideApplied;DFTapWindow=v.window;
            DFTapScreen=[parent convertPoint:CGPointMake(native.x,native.y) toCoordinateSpace:host.window.screen.coordinateSpace];
        }
        LPLog(@"folder-moving side=%d close=%d model=%@ live=%@ tap=%@ encoded=%@ landing=%@",
           gDockSideApplied,DFClosing,NSStringFromCGPoint(s),NSStringFromCGPoint(ps),NSStringFromCGPoint(tp),NSStringFromCGPoint(CGPointMake(native.x,native.y)),NSStringFromCGPoint(CGPointMake(landing.x,landing.y)));
    }else if(!oldMatch)return NO;
    CGPoint pivot=CGPointMake(ans.x,ans.y);
    // Cancel the parent's quarter-turn (or mirror) about the original miniature
    // center, not about the far-away zoom pivot. All original spring scale
    // animations remain in place; at scale=1 the miniature center is unchanged.
    CGAffineTransform r=redirected?CGAffineTransformIdentity:MSBDDockSideIconTransform(gDockSideApplied);
    CGPoint delta=CGPointMake(s.x-pivot.x,s.y-pivot.y);
    r.tx=delta.x-(r.a*delta.x+r.c*delta.y);r.ty=delta.y-(r.b*delta.x+r.d*delta.y);
    [CATransaction begin];[CATransaction setDisableActions:YES];
    l.anchorPoint=CGPointMake((pivot.x-b.origin.x)/b.size.width,(pivot.y-b.origin.y)/b.size.height);
    l.position=pivot;
    if(!redirected)l.sublayerTransform=CATransform3DMakeAffineTransform(r);
    else if(!DFNear(native,landing,.01))l.sublayerTransform=CATransform3DMakeTranslation(landing.x-native.x,landing.y-native.y,0);
    [CATransaction commit];
    objc_setAssociatedObject(l,DFWrapperKey,@[@(gDockSideApplied),[NSValue valueWithCGPoint:ap],[NSValue valueWithCGPoint:raw],[NSValue valueWithCATransform3D:l.sublayerTransform]],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DFMarked addObject:l];
    DFSourceIcon=v;DFParent=DFUpright(v);DFLastAnimator=DFActive;DFSessionSide=gDockSideApplied;
    LPLog(@"folder-wrapper pivot side=%d upright=%d scale=%.4f raw=%@ corrected=%@ source=%@ priorTarget=%@ center=%@",gDockSideApplied,redirected,scale,NSStringFromCGPoint(raw),NSStringFromCGPoint(pivot),NSStringFromCGPoint(s),NSStringFromCGPoint(wrong),NSStringFromCGPoint(local));
    return YES;
}
static CAAnimation *DMFolderSideAnimation(CALayer *l,CAAnimation *a,NSString *key) {
    BFZoomTraceAnimation(l,a,key,NO,YES);
    if(!DFInstalled||!gDockSideApplied||!NSThread.isMainThread)return a;
    if(DFActive && [a isKindOfClass:CAPropertyAnimation.class] && [((CAPropertyAnimation *)a).keyPath isEqualToString:@"transform.scale.x"] &&
       [l.delegate isKindOfClass:objc_getClass("SBFTouchPassThroughView")])
        LPLog(@"folder-wrapper raw side=%d host=%d p=%@ b=%@ anchor=%@",gDockSideApplied,l.superlayer==gDockSideHost.layer,NSStringFromCGPoint(l.position),NSStringFromCGRect(l.bounds),NSStringFromCGPoint(l.anchorPoint));
    if(DFActive){
        BOOL fixed=DFFixStockWrapper(l,a,DFSource(DFActive));
        BFZoomTraceAnimation(l,a,key,fixed,NO);
    }
    UIView *v=DFSourceIcon,*p=DFParent;
    if(!DFValid(v)||DFSessionSide!=gDockSideApplied||!DFLastAnimator)return a;
    id d=l.delegate;
    NSArray *record=objc_getAssociatedObject(l,DFWrapperKey);
    BOOL corrected=record.count==4 && [record[0] intValue]==gDockSideApplied && l.superlayer==gDockSideHost.layer;
    if(![d isKindOfClass:objc_getClass("SBFTouchPassThroughView")]||(!corrected&&(!p||p!=DFUpright(v)||l.superlayer!=p.layer)))return a;
    if([a isKindOfClass:CAPropertyAnimation.class] && [((CAPropertyAnimation *)a).keyPath isEqualToString:@"transform.scale.x"]){
        LPLog(@"folder-wrapper active side=%d p=%@ b=%@ anchor=%@",gDockSideApplied,NSStringFromCGPoint(l.position),NSStringFromCGRect(l.bounds),NSStringFromCGPoint(l.anchorPoint));
    }
    if(![key isEqualToString:@"SBDockIconZoomDownMatchMoveKey"]||object_getClass(a)!=LPMatchClass||DFGet(a,"sourceLayer")!=v.layer)return a;
    CAAnimation *copy=[a copy];if(!copy||copy==a||object_getClass(copy)!=LPMatchClass||DFGet(copy,"sourceLayer")!=v.layer)return a;
    const char *gs[]={"appliesX","appliesY","appliesRotation","appliesScale"};
    const char *ss[]={"setAppliesX:","setAppliesY:","setAppliesRotation:","setAppliesScale:"};
    for(unsigned j=0;j<4;j++){
        SEL g=sel_registerName(gs[j]),s=sel_registerName(ss[j]);
        if(!LPBoolGetter(a,g)||!LPBoolGetter(copy,g)||!LPBoolSetter(copy,s))return a;
        LPBoolWrite(copy,s,NO);if(LPBoolRead(copy,g))return a;
    }
    LPLog(@"folder-match corrected side=%d native key=%@",gDockSideApplied,key);return copy;
}
