#pragma once
#include "DMHomeGeometry.h"
// Fix only the proved offscreen native answer for a single actual Dock app.
// Do not replace native zoom, timing, match-move handling or Dock layout.
static NSString *DHBundle(id layout) {
    id items=DFGet(layout,"allItems");
    id item=nil;
    if([items isKindOfClass:NSArray.class]||[items isKindOfClass:NSOrderedSet.class]){
        if([items count]==1)item=[items firstObject];
    }else if([items isKindOfClass:NSSet.class]){
        if([items count]==1)item=[items anyObject];
    }
    id b=DFGet(item,"bundleIdentifier");
    return [b isKindOfClass:NSString.class]&&[b length]>0?b:nil;
}
static void DHFind(UIView *v,NSString *bundle,NSMutableArray<UIView *> *found,unsigned *budget) {
    if(!v||!*budget||found.count>1)return;--*budget;
    if([v isKindOfClass:objc_getClass("SBIconView")]&&DMIsDockIcon(v)){
        id b=DFGet(DFGet(v,"icon"),"applicationBundleID");
        if([b isEqual:bundle])[found addObject:v];
        return;
    }
    for(UIView *child in v.subviews)DHFind(child,bundle,found,budget);
}
static CGRect (*DHFrame0)(id,SEL,id);
static CGRect DHFrame(id self,SEL sel,id layout) {
    CGRect raw=DHFrame0(self,sel,layout);
    if(!gTweakOn||!gDockSideApplied||!NSThread.isMainThread||CGRectIsEmpty(raw)||CGRectIsNull(raw)||
       ![self isKindOfClass:UIViewController.class]||!((UIViewController *)self).isViewLoaded)return raw;
    UIView *root=((UIViewController *)self).view,*host=gDockSideHost;
    UIWindow *w=root.window,*hw=host.window;
    if(!hw||hw.screen!=UIScreen.mainScreen||(w&&w.screen!=hw.screen))return raw;
    id<UICoordinateSpace> screen=hw.screen.coordinateSpace;
    CGRect sb=screen.bounds;
    // The grid switcher can ask before its view is mounted. Accept that
    // specific case only with the exact upright full-screen basis.
    if(!w){
        if(!CGRectEqualToRect(root.bounds,sb))return raw;
        CGPoint z=[root convertPoint:root.bounds.origin toCoordinateSpace:screen];
        CGPoint ex=[root convertPoint:CGPointMake(root.bounds.origin.x+1,root.bounds.origin.y) toCoordinateSpace:screen];
        CGPoint ey=[root convertPoint:CGPointMake(root.bounds.origin.x,root.bounds.origin.y+1) toCoordinateSpace:screen];
        if(hypot(z.x-sb.origin.x,z.y-sb.origin.y)>.25||hypot(ex.x-z.x-1,ex.y-z.y)>.05||hypot(ey.x-z.x,ey.y-z.y-1)>.05)return raw;
    }
    CGPoint point=[root convertPoint:LPMid(raw) toCoordinateSpace:screen];
    int side=gDockSideApplied;
    if(side==1?point.x>=CGRectGetMinX(sb):point.x<=CGRectGetMaxX(sb))return raw;
    SEL loc=sel_registerName("homeScreenIconLocationForAppLayout:");
    Method m=class_getInstanceMethod(object_getClass(self),loc);
    if(!m||strcmp(method_getTypeEncoding(m)?:"","@24@0:8@16"))return raw;
    id location=((id(*)(id,SEL,id))objc_msgSend)(self,loc,layout);
    if(![location isKindOfClass:NSString.class]||!MSBDZoomLocationIsDock([(NSString *)location UTF8String]))return raw;
    NSString *bundle=DHBundle(layout);
    if(!bundle){LPLog(@"homefix skip side=%d reason=layout-id raw=%@",side,NSStringFromCGRect(raw));return raw;}
    UIView *dock=DMDockSideDockViewIn(host);
    if(!dock||dock.window!=host.window)return raw;
    NSMutableArray<UIView *> *found=[NSMutableArray array];unsigned budget=900;DHFind(dock,bundle,found,&budget);
    if(found.count!=1){LPLog(@"homefix skip side=%d reason=icon-count count=%lu",side,(unsigned long)found.count);return raw;}
    UIView *icon=found.firstObject;
    if(!icon.window||icon.window!=host.window )return raw;
    CGPoint ip=[icon convertPoint:LPMid(icon.bounds) toCoordinateSpace:screen];
    CGPoint edge=[dock convertPoint:CGPointMake(CGRectGetMidX(dock.bounds),CGRectGetMaxY(dock.bounds)) toCoordinateSpace:screen];
    DHPoint corrected;int mode=0;
    double size=MAX(icon.bounds.size.width,icon.bounds.size.height);
    if(!DHCorrectTarget((DHPoint){point.x-sb.origin.x,point.y-sb.origin.y},(DHPoint){ip.x-sb.origin.x,ip.y-sb.origin.y},
        side,sb.size.width,sb.size.height,size,edge.x-sb.origin.x,gDockSideHomeRoom,&corrected,&mode)){
        LPLog(@"homefix skip side=%d reason=geometry raw=%@ icon=%@ edge=%@ size=%.2f room=%.2f",side,NSStringFromCGPoint(point),NSStringFromCGPoint(ip),NSStringFromCGPoint(edge),size,gDockSideHomeRoom);
        return raw;
    }
    CGPoint target=CGPointMake(corrected.x+sb.origin.x,corrected.y+sb.origin.y);
    CGPoint local=[root convertPoint:target fromCoordinateSpace:screen];
    CGRect fixed=CGRectOffset(raw,local.x-CGRectGetMidX(raw),local.y-CGRectGetMidY(raw));
    LPLog(@"homefix side=%d mode=%d raw=%@ icon=%@ edge=%@ target=%@ rect=%@",side,mode,NSStringFromCGPoint(point),NSStringFromCGPoint(ip),NSStringFromCGPoint(edge),NSStringFromCGPoint(target),NSStringFromCGRect(fixed));
    return fixed;
}
static void DMHomeFixInstall(void) {
    Class c=objc_getClass("SBFluidSwitcherViewController");
    BOOL ok=DFMethod(c,"homeScreenIconFrameForAppLayout:","{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8@16",(IMP)DHFrame,(IMP *)&DHFrame0);
    LPLog(@"homefix hook=%d",ok);
}
