#pragma once
#include "DMLibraryFadeMotion.h"
// Owned graphics only: native fade controls opacity and lifecycle. Add a
// transform to the content layers for that transition; never write their
// model transform, change the background or replace the native completion.
static NSString *const DMFadeScaleKey=@"msbd.launchpad.centerScale";
static NSMapTable *DMFadeScaleStates;
@interface MSBDLaunchpadScaleState:NSObject
@property(nonatomic) unsigned turn;
@property(nonatomic) BOOL active;
@property(nonatomic,strong) NSHashTable<CALayer *> *layers;
@end
@implementation MSBDLaunchpadScaleState
@end
static MSBDLaunchpadScaleState *DMFadeScaleState(id a) {
    if (!DMFadeScaleStates) DMFadeScaleStates=[NSMapTable weakToStrongObjectsMapTable];
    MSBDLaunchpadScaleState *s=[DMFadeScaleStates objectForKey:a];
    if (!s) {s=[MSBDLaunchpadScaleState new];s.layers=[NSHashTable weakObjectsHashTable];[DMFadeScaleStates setObject:s forKey:a];}
    return s;
}
static id DMFadeObject(id obj,const char *getter) {
    SEL c=sel_registerName(getter);
    Method m=obj?class_getInstanceMethod(object_getClass(obj),c):NULL;
    const char *t=m?method_getTypeEncoding(m):NULL;
    return t&&!strcmp(t,"@16@0:8")?((id(*)(id,SEL))objc_msgSend)(obj,c):nil;
}
static BOOL DMFadeAnimated(id ctx) {
    SEL c=sel_registerName("wantsAnimation");
    Method m=ctx?class_getInstanceMethod(object_getClass(ctx),c):NULL;
    const char *t=m?method_getTypeEncoding(m):NULL;
    return t&&(!strcmp(t,"B16@0:8")||!strcmp(t,"c16@0:8"))&&((BOOL(*)(id,SEL))objc_msgSend)(ctx,c);
}
static UIView *DMFadeView(id info,const char *getter) {
    id v=DMFadeObject(info,getter);return [v isKindOfClass:UIView.class]?v:nil;
}
static id DMFadePresentation(id ctx,id a) {
    // Known 17.0 protocol: transition context.userInfo contains the modal
    // presentation context. Some variants expose the getters directly.
    id u=DMFadeObject(ctx,"userInfo");
    if (DMFadeView(u,"libraryView") || DMFadeView(u,"podScrollView")) return u;
    if (DMFadeView(ctx,"libraryView") || DMFadeView(ctx,"podScrollView")) return ctx;
    // Strictly inspect object ivars in the known native animator, only if
    // the returned object actually implements the documented context getters.
    unsigned n=0; Ivar *iv=class_copyIvarList(object_getClass(a),&n); id result=nil;
    for (unsigned i=0;i<n&&i<32;i++) {
        const char *t=ivar_getTypeEncoding(iv[i]),*name=ivar_getName(iv[i]);
        if(!t||t[0]!='@'||!name||!strcasestr(name,"context"))continue;
        id q=object_getIvar(a,iv[i]); if(DMFadeView(q,"libraryView")||DMFadeView(q,"podScrollView")){result=q;break;}
    }
    free(iv);return result;
}
static BOOL DMFadeHas(UIView *parent,UIView *child){return parent&&child&&(parent==child||[child isDescendantOfView:parent]);}
static BOOL DMFadeContentOK(UIView *v,UIView *bg,UIView *source,UIView *icon) {
    if(!v||!v.window||v.window.screen!=UIScreen.mainScreen||v.bounds.size.width<8||v.bounds.size.height<8||
        DMFadeHas(v,bg)||DMFadeHas(v,source)||DMFadeHas(v,icon)||DMFadeHas(icon,v)||!CATransform3DIsIdentity(v.layer.transform))return NO;
    for(NSString *k in v.layer.animationKeys) {
        if([k isEqual:DMFadeScaleKey])continue;
        CAAnimation *an=[v.layer animationForKey:k];
        if([an isKindOfClass:CAPropertyAnimation.class]&&[((CAPropertyAnimation *)an).keyPath hasPrefix:@"transform"])return NO;
    }
    return YES;
}
static NSArray<UIView *> *DMFadeContents(id info) {
    UIView *root=DMFadeView(info,"libraryView"),*scroll=DMFadeView(info,"podScrollView"),*search=DMFadeView(info,"searchBar");
    UIView *bg=DMFadeView(info,"backgroundView"),*source=DMFadeView(info,"sourceContainerView"),*icon=DMProbeLibraryIcon();
    // Prefer exact scroll + search, avoiding scaling a blur/background.
    NSMutableArray *a=[NSMutableArray array];
    if(DMFadeContentOK(scroll,bg,source,icon)) [a addObject:scroll];
    if(DMFadeContentOK(search,bg,source,icon)&&!DMFadeHas(scroll,search)&&!DMFadeHas(search,scroll)) [a addObject:search];
    if(!a.count&&bg&&source&&DMFadeContentOK(root,bg,source,icon)) [a addObject:root];
    LPLog(@"fade-content root=%@ scroll=%@ search=%@ bg=%@ source=%@ selected=%lu",
          NSStringFromClass(root.class),NSStringFromClass(scroll.class),NSStringFromClass(search.class),NSStringFromClass(bg.class),NSStringFromClass(source.class),(unsigned long)a.count);
    return a;
}
static CATransform3D DMFadeTransform(UIView *v,double scale) {
    id<UICoordinateSpace> screen=v.window.screen.coordinateSpace;
    CGPoint center=LPMid(screen.bounds);
    CGPoint pivot=[screen convertPoint:center toCoordinateSpace:v];
    CGRect b=v.layer.bounds; CGPoint a=v.layer.anchorPoint;
    DMFadePoint off=DMFadePivotOffset(scale,(DMFadePoint){pivot.x,pivot.y},
        (DMFadePoint){b.origin.x+b.size.width*a.x,b.origin.y+b.size.height*a.y});
    return CATransform3DMakeAffineTransform(CGAffineTransformMake(scale,0,0,scale,off.x,off.y));
}
static BOOL DMFadeTransformSafe(CATransform3D t) {
    if(!CATransform3DIsAffine(t))return NO;CGAffineTransform f=CATransform3DGetAffineTransform(t);
    return isfinite(f.a)&&isfinite(f.d)&&isfinite(f.b)&&isfinite(f.c)&&isfinite(f.tx)&&isfinite(f.ty)&&
        f.a>=.98&&f.a<=1.07&&fabs(f.a-f.d)<.001&&fabs(f.b)<.001&&fabs(f.c)<.001&&fabs(f.tx)<200&&fabs(f.ty)<200;
}
static void DMFadeScaleClear(MSBDLaunchpadScaleState *s) {
    if(!s)return;
    for(CALayer *l in s.layers.allObjects)[l removeAnimationForKey:DMFadeScaleKey];
    [s.layers removeAllObjects];s.active=NO;
}
static void DMFadeScaleApply(id a,id ctx,long long ep,unsigned turn) {
    MSBDLaunchpadScaleState *s=[DMFadeScaleStates objectForKey:a];
    if(!s.active||s.turn!=turn)return;
    id info=DMFadePresentation(ctx,a);
    if(!info){LPLog(@"fade-scale skip missing presentation ctx=%@",NSStringFromClass([ctx class]));return;}
    NSArray<UIView *> *views=DMFadeContents(info);
    if(!views.count)return;
    // Native opacity continues at its own pace. Match the measured Mac
    // 0.25-second shift, same begin transaction; no fake UI or display link.
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(UIView *v in views){
        CALayer *l=v.layer;CATransform3D from=DMFadeTransform(v,DMFadeScaleStart((int)ep)),to=DMFadeTransform(v,DMFadeScaleEnd((int)ep));
        if([l animationForKey:DMFadeScaleKey]&&l.presentationLayer&&DMFadeTransformSafe(l.presentationLayer.transform))
            from=l.presentationLayer.transform;
        if(!DMFadeTransformSafe(from)||!DMFadeTransformSafe(to))continue;
        CABasicAnimation *z=[CABasicAnimation animationWithKeyPath:@"transform"];
        z.fromValue=[NSValue valueWithCATransform3D:from];z.toValue=[NSValue valueWithCATransform3D:to];
        z.duration=.25;z.timingFunction=[CAMediaTimingFunction functionWithName:ep==1?kCAMediaTimingFunctionEaseIn:kCAMediaTimingFunctionEaseOut];
        z.fillMode=kCAFillModeForwards;z.removedOnCompletion=NO;
        [l addAnimation:z forKey:DMFadeScaleKey];[s.layers addObject:l];
        LPLog(@"fade-scale ep=%lld class=%@ %.4f->%.4f duration=.25 side=%d beside=%d",ep,NSStringFromClass(v.class),from.m11,to.m11,gDockSideApplied,gLaunchpadLeft);
    }
    [CATransaction commit];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(s.turn==turn)DMFadeScaleClear(s);
    });
}

