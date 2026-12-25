#pragma once
#include "DMLibraryStackDirection.h"
// Exact 17.1.1 diagnostic classes and measured three-layer geometry.
// No change to the front background, its four app images, native sizes,
// transforms, z-order, materials or opacity.
static BOOL LPStackHookReady;
static __weak UIView *LPStackOwner;
static int LPStackLastSide=-1;
static Class LPStackClass,LPStackBGClass;
static BOOL LPStackWanted(void) {
    return LPEnabled && LPStackHookReady && gTweakOn && !gLaunchpadIcon && gShowFinder;
}
static UIView *LPStackFind(UIView *root,int depth) {
    if (!root || depth<0) return nil;
    if ([root class]==LPStackClass) return root;
    for (UIView *v in root.subviews) {
        UIView *found=LPStackFind(v,depth-1);
        if (found) return found;
    }
    return nil;
}
static BOOL LPStackDockOwnsIcon(UIView *icon) {
    if (DMIsDockIcon(icon)) return YES;
    // The indicator can be a direct child in the bottom Dock rather than
    // a member of the platter's app row. Require the real Dock ancestor.
    Class dockClass=objc_getClass("SBFloatingDockView");
    for (UIView *v=icon.superview;v;v=v.superview)
        if ([v isKindOfClass:dockClass]) return YES;
    return NO;
}
static void LPStackApply(UIView *stack,UIView *icon) {
    if (!NSThread.isMainThread || !LPStackHookReady || !stack || !icon || !icon.window ||
        icon.window.screen!=UIScreen.mainScreen || !LPStackDockOwnsIcon(icon) || ![stack isDescendantOfView:icon]) return;
    int side=gDockSideApplied;
    if (side<0 || side>2 || (side && (!DMDockSideInHost(icon)||MSBDDockSideIconTurnSide(icon)!=side))) return;
    BOOL want=LPStackWanted();
    // Restore the original look when the feature is disabled.
    if (!want && LPStackOwner!=icon) return;
    int direction=want?side:1;
    UIView *front=nil,*rear[2]={nil,nil};
    CGFloat widths[2]={0,0};
    CGFloat w=stack.bounds.size.width,h=stack.bounds.size.height;
    if (w<12 || fabs(w-h)>1.) return;
    unsigned count=0;
    for (UIView *v in stack.subviews) {
        if ([v class]!=LPStackBGClass) continue;
        count++;
        CGFloat z=v.bounds.size.width;
        if (fabs(z-v.bounds.size.height)>1.) return;
        if (fabs(z-w)<1.) { if (front) return; front=v; }
        else if (fabs(z-w*.875)<1.) { if (rear[0]) return; rear[0]=v; widths[0]=z; }
        else if (fabs(z-w*.75)<1.) { if (rear[1]) return; rear[1]=v; widths[1]=z; }
        else return;
    }
    if (count!=3 || !front || !rear[0] || !rear[1]) return;
    CGPoint anchor=front.center,targets[2];
    if (!isfinite(anchor.x)||!isfinite(anchor.y)) return;
    for (int j=0;j<2;j++) {
        CGPoint old=rear[j].center;
        double d=hypot(old.x-anchor.x,old.y-anchor.y);
        // Preserve measured center separation, not hardcoded screen points.
        // Native axes or previously moved axes both satisfy this check.
        if (!isfinite(d)||fabs(d-(w-widths[j]))>fmax(1.,w*.04) ||
            fmin(fabs(old.x-anchor.x),fabs(old.y-anchor.y))>1.) return;
        DMLibraryXY v=DMLibraryStackVector(direction,d);
        targets[j]=CGPointMake(anchor.x+v.x,anchor.y+v.y);
    }
    BOOL changed[2];
    for (int j=0;j<2;j++) { CGPoint old=rear[j].center; changed[j]=hypot(old.x-targets[j].x,old.y-targets[j].y)>.01; }
    BOOL moved=changed[0]||changed[1];
    if (moved) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        for (int j=0;j<2;j++) if (changed[j]) rear[j].center=targets[j];
        [CATransaction commit];
    }
    BOOL fresh=LPStackOwner!=icon || LPStackLastSide!=direction;
    LPStackOwner=want?icon:nil; LPStackLastSide=want?direction:-1;
    if (fresh)
        LPLog(@"direction-static side=%d wanted=%d front=%.2f,%.2f middle=%.2f,%.2f rear=%.2f,%.2f",
              side,want,anchor.x,anchor.y,targets[0].x,targets[0].y,targets[1].x,targets[1].y);
}
static void LPStackRefreshIcon(UIView *icon) {
    if (!LPStackHookReady || !icon || icon!=DMProbeLibraryIcon()) return;
    @try { LPStackApply(LPStackFind(icon,5),icon); } @catch(NSException *e) { LPLog(@"direction-static skipped"); }
}
static void (*LPStackLayout0)(id,SEL);
static void LPStackLayout(id stack,SEL cmd) {
    LPStackLayout0(stack,cmd);
    if (!LPStackHookReady || !NSThread.isMainThread) return;
    UIView *icon=DMProbeLibraryIcon();
    if (icon && [(UIView *)stack isDescendantOfView:icon]) {
        @try { LPStackApply(stack,icon); } @catch(NSException *e) { LPLog(@"direction-static skipped"); }
    }
}
static void LPStackInstall(void) {
    LPStackClass=objc_getClass("SBHLibraryCategoryStackView");
    LPStackBGClass=objc_getClass("_SBHLibraryCategoryStackViewBackgroundView");
    Method m=LPStackClass?class_getInstanceMethod(LPStackClass,@selector(layoutSubviews)):NULL;
    const char *t=m?method_getTypeEncoding(m):NULL;
    if (!LPStackBGClass || !t || strcmp(t,"v16@0:8")) {
        LPLog(@"direction-hook skipped abi=%s",t?:"missing"); return;
    }
    MSHookMessageEx(LPStackClass,@selector(layoutSubviews),(IMP)LPStackLayout,(IMP *)&LPStackLayout0);
    LPStackHookReady=(LPStackLayout0!=NULL);
    LPLog(@"direction-hook ready=%d",LPStackHookReady);
    LPStackRefreshIcon(DMProbeLibraryIcon());
}
static BOOL LPStackDirectionReady(int side) {
    return LPStackWanted() && (side==0||side==2) && LPStackOwner && LPStackLastSide==side;
}
