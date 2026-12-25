// Scoped source-X correction and diagnostic logging. Include ONCE from Dock.x.
// No snapshot, presentation-layer writes, retiming or replacement completions.
#pragma once
#include "DMLibrarySourceX.h"
#include "DMLibrarySideXY.h"
#include "DMLibraryMatchAxes.h"
#include "DMLibraryLanding.h"
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
#include <math.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <stdarg.h>

extern UIView *DMProbeLibraryIcon(void);
static BOOL LPEnabled;
static BOOL LPInstallAttempted;
static unsigned LPSerial;
static __weak UIView *LPDock, *LPPlate;
static CGRect LPSlot, LPStock;
static NSUInteger LPLayoutGen;
static NSMapTable *LPIDs;
// Release build: custom trace output is disabled at compile time.
// No formatting, queue, file I/O or evaluation of log-only arguments.
static inline void LPLogDisabled(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);
static inline void LPLogDisabled(NSString *fmt, ...) { (void)fmt; }
#define LPLog(...) do { if(0) LPLogDisabled(__VA_ARGS__); } while(0)
// Weak, identity-based keys. No pointers, app names or icon bitmaps in the file.
static unsigned LPID(id obj) {
    if (!obj) return 0;
    NSNumber *n=[LPIDs objectForKey:obj];
    if (!n) {n=@(++LPSerial); [LPIDs setObject:n forKey:obj];}
    return n.unsignedIntValue;
}
static CGPoint LPMid(CGRect b) {return CGPointMake(CGRectGetMidX(b),CGRectGetMidY(b));}
static CGPoint LPPoint(UIView *v, BOOL live) {
    UIWindow *w=v.window;
    if (!w || w.screen!=UIScreen.mainScreen) return CGPointMake(NAN,NAN);
    if (!live) return [v convertPoint:LPMid(v.bounds) toCoordinateSpace:w.screen.coordinateSpace];
    CALayer *a=v.layer.presentationLayer,*b=w.layer.presentationLayer;
    if (!a || !b) return CGPointMake(NAN,NAN);
    CALayer *root=a;
    for (int depth=0; root && root!=b && root.modelLayer!=w.layer && depth<64; ++depth) root=root.superlayer;
    if (!root || (root!=b && root.modelLayer!=w.layer)) return CGPointMake(NAN,NAN);
    return [w convertPoint:[a convertPoint:LPMid(a.bounds) toLayer:root] toCoordinateSpace:w.screen.coordinateSpace];
}
// Capture the pair from the SAME existing self.bounds query. No extra layout call.
typedef struct { DMDockMetrics *target; CGRect stock; } LPRequest;
static LPRequest *LPRequestNow;
static void LPLayout(UIView *dock, UIView *platter, CGRect raw, CGRect adjusted) {
    if (!LPEnabled || !NSThread.isMainThread || !dock.window || dock.window.screen!=UIScreen.mainScreen) return;
    if (LPDock!=dock || LPPlate!=platter || !CGRectEqualToRect(LPSlot,adjusted) || !CGRectEqualToRect(LPStock,raw)) LPLayoutGen++;
    LPDock=dock; LPPlate=platter; LPStock=raw; LPSlot=adjusted;
}
#define LPDockLog(...) do {} while(0)
#include "DMLibraryStackStyle.h"
@interface MSBDLPTraceState : NSObject
@property(nonatomic) unsigned turn, aid, ctx, ticks, queries, shifts;
@property(nonatomic) long long ep;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL fixX,layoutBeside,tailBottom;
@property(nonatomic) BOOL stackOpen,stackAnchorValid,stackClose;
@property(nonatomic) int stackSide;
@property(nonatomic) CGPoint stackAnchor;
@property(nonatomic) CGPoint sourceModel, sourcePresentation;
@property(nonatomic) CGFloat sourceWidth, sourceTolerance;
@property(nonatomic,strong) NSMutableIndexSet *fixedPods;
@property(nonatomic,strong) NSMapTable<CALayer *, NSNumber *> *wrapperCorrections;
@property(nonatomic) BOOL timedCleanup;
// Side-only state, intentionally separate from the verified bottom branch.
@property(nonatomic) BOOL fixSide,sideTimedCleanup,sideAlign;
@property(nonatomic) int side;
@property(nonatomic) CGSize sideScreen;
@property(nonatomic,strong) NSMapTable<CALayer *, NSValue *> *sideCorrections;
@end
@implementation MSBDLPTraceState
@end
static NSMapTable *LPStates;
static MSBDLPTraceState *LPState(id a) {
    MSBDLPTraceState *s=[LPStates objectForKey:a];
    if (!s) {
        s=[MSBDLPTraceState new]; s.aid=LPID(a); s.ep=-1;
        [LPStates setObject:s forKey:a];
    }
    return s;
}
static NSArray *LPArray(id a,const char *key) {
    Ivar iv=class_getInstanceVariable(object_getClass(a),key);
    const char *t=iv ? ivar_getTypeEncoding(iv) : NULL;
    if (!t || t[0]!='@') return nil;
    id v=object_getIvar(a,iv);
    return [v isKindOfClass:NSArray.class] && [v count]<=64 ? v : nil;
}

// Only during one native display-link call, allow the original setter to
// keep the presentation wrapper's X at model X. No model-layer position
// or unrelated CALayer mutation is intercepted.
static NSMapTable<CALayer *,NSNumber *> *LPPositionScope;
static NSMapTable<CALayer *,NSValue *> *LPSidePositionScope;
static void (*LPPosition0)(id,SEL,CGPoint);
static unsigned LPPositionHits;
static void LPPosition(id layer,SEL sel,CGPoint pos) {
    if (LPPositionScope && NSThread.isMainThread) {
        NSNumber *center=[LPPositionScope objectForKey:layer];
        if (center && isfinite(pos.x) && pos.x<center.doubleValue-30.) {
            pos.x=center.doubleValue; LPPositionHits++;
        }
    }
    if (LPSidePositionScope && NSThread.isMainThread) {
        NSValue *value=[LPSidePositionScope objectForKey:layer];
        if (value) {
            CGPoint center=value.CGPointValue;
            if (isfinite(pos.x) && isfinite(pos.y) && hypot(pos.x-center.x,pos.y-center.y)>2.) {
                pos=center; LPPositionHits++;
            }
        }
    }
    LPPosition0(layer,sel,pos);
}
static void LPReleaseWrapperX(MSBDLPTraceState *s) {
    if (!s.wrapperCorrections.count) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *l in s.wrapperCorrections.keyEnumerator) {
        NSNumber *n=[s.wrapperCorrections objectForKey:l];
        if (n && CATransform3DEqualToTransform(l.sublayerTransform,CATransform3DMakeTranslation(n.doubleValue,0,0)))
            l.sublayerTransform=CATransform3DIdentity;
    }
    [CATransaction commit];
    [s.wrapperCorrections removeAllObjects];
}
static BOOL LPFixActive(MSBDLPTraceState *s) {
    return s.active && s.ep==0 && s.fixX && s.fixedPods.count &&
        gTweakOn && gLaunchpadLeft && gShowFinder && !gDockSideApplied;
}
static NSMapTable *LPWrapperMap(id a,MSBDLPTraceState *s) {
    if (!LPFixActive(s)) return nil;
    NSArray *pods=LPArray(a,"_flyingPodViews"),*wraps=LPArray(a,"_flyingPodWrapperViews");
    if (!pods.count || pods.count!=wraps.count) return nil;
    NSMapTable *map=[NSMapTable strongToStrongObjectsMapTable];
    [s.fixedPods enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop) {
        if (i>=pods.count) return;
        UIView *v=pods[i],*w=wraps[i];
        if (![v isKindOfClass:UIView.class] || ![w isKindOfClass:UIView.class] ||
            !v.window || v.window!=w.window || w.window.screen!=UIScreen.mainScreen ||
            ![v isDescendantOfView:w]) return;
        CALayer *m=w.layer,*p=m.presentationLayer;
        if (p && p!=m && CATransform3DIsIdentity(m.transform) && CATransform3DIsIdentity(p.transform) &&
            isfinite(m.position.x)) [map setObject:@(m.position.x) forKey:p];
    }];
    return map;
}
// Fallback for native CoreAnimation updates that bypass Obj-C setter.
// Apply inverse X as a model sublayer transform: this shifts the pod,
// without touching wrapper position, native pod position/transform or Y.
static void LPApplyWrapperX(id a,MSBDLPTraceState *s) {
    if (!LPFixActive(s)) { LPReleaseWrapperX(s); return; }
    NSArray *pods=LPArray(a,"_flyingPodViews"),*wraps=LPArray(a,"_flyingPodWrapperViews");
    if (!pods.count || pods.count!=wraps.count) { LPReleaseWrapperX(s); return; }
    if (!s.wrapperCorrections) s.wrapperCorrections=[NSMapTable weakToStrongObjectsMapTable];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    [s.fixedPods enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop) {
        if (i>=pods.count) return;
        UIView *v=pods[i],*w=wraps[i];
        if (![v isKindOfClass:UIView.class] || ![w isKindOfClass:UIView.class] ||
            !v.window || v.window!=w.window || w.window.screen!=UIScreen.mainScreen ||
            ![v isDescendantOfView:w]) return;
        CALayer *m=w.layer,*p=m.presentationLayer;
        if (!p || !CATransform3DIsIdentity(m.transform) || !CATransform3DIsIdentity(p.transform)) return;
        NSNumber *previous=[s.wrapperCorrections objectForKey:m];
        CATransform3D expected=previous?CATransform3DMakeTranslation(previous.doubleValue,0,0):CATransform3DIdentity;
        if (!CATransform3DEqualToTransform(m.sublayerTransform,expected) && !CATransform3DIsIdentity(m.sublayerTransform)) return;
        CGPoint model=LPPoint(w,NO),live=LPPoint(w,YES);
        double dx=p.position.x-m.position.x;
        // Verify the horizontal local displacement equals the real screen
        // displacement. Reject rotated, scaled or unknown coordinate spaces.
        if (!isfinite(model.x)||!isfinite(live.x)||fabs(dx-(live.x-model.x))>2.) return;
        double undo=DMLibraryWrapperUndo(s.sourceWidth,m.position.x,p.position.x,previous!=nil);
        if (fabs(dx)>s.sourceWidth*1.25) return;
        if (!previous && undo==0) return;
        if (previous && fabs(undo-previous.doubleValue)<.05 && CATransform3DEqualToTransform(m.sublayerTransform,expected)) return;
        m.sublayerTransform=CATransform3DMakeTranslation(undo,0,0);
        [s.wrapperCorrections setObject:@(undo) forKey:m];
        if (i==0 || i==3 || i==7) LPLog(@"fix-wrapper a=%u n=%u i=%lu live=%.2f model=%.2f undo=%.2f",s.aid,s.turn,(unsigned long)i,live.x,model.x,undo);
    }];
    [CATransaction commit];
    if (s.wrapperCorrections.count && !s.timedCleanup) {
        s.timedCleanup=YES; unsigned turn=s.turn;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (s.turn==turn) { LPReleaseWrapperX(s); s.timedCleanup=NO; }
        });
    }
}

// Side correction uses a full screen-space vector. The wrapper's local
// coordinate basis may be rotated/reflected; convert both endpoints
// into its local model coordinates before taking their difference.
static BOOL LPSideActive(MSBDLPTraceState *s) {
    CGSize z=UIScreen.mainScreen.coordinateSpace.bounds.size;
    return s.active && s.ep==0 && s.fixSide && s.fixedPods.count &&
        gTweakOn && gShowFinder && s.layoutBeside==gLaunchpadLeft &&
        (s.side==1 || s.side==2) && s.side==gDockSideApplied &&
        CGSizeEqualToSize(z,s.sideScreen);
}
static void LPReleaseSide(MSBDLPTraceState *s) {
    if (!s.sideCorrections.count) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *l in s.sideCorrections.keyEnumerator) {
        NSValue *n=[s.sideCorrections objectForKey:l];
        CGPoint q=n.CGPointValue;
        if (n && CATransform3DEqualToTransform(l.sublayerTransform,CATransform3DMakeTranslation(q.x,q.y,0)))
            l.sublayerTransform=CATransform3DIdentity;
    }
    [CATransaction commit];
    [s.sideCorrections removeAllObjects];
}
static NSMapTable *LPSideWrapperMap(id a,MSBDLPTraceState *s) {
    if (!LPSideActive(s)) return nil;
    NSArray *pods=LPArray(a,"_flyingPodViews"),*wraps=LPArray(a,"_flyingPodWrapperViews");
    if (!pods.count || pods.count!=wraps.count) return nil;
    NSMapTable *map=[NSMapTable strongToStrongObjectsMapTable];
    [s.fixedPods enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop){
        if (i>=pods.count) return;
        UIView *v=pods[i],*w=wraps[i];
        if (![v isKindOfClass:UIView.class] || ![w isKindOfClass:UIView.class] ||
            !v.window || v.window!=w.window || w.window.screen!=UIScreen.mainScreen || ![v isDescendantOfView:w]) return;
        CALayer *m=w.layer,*p=m.presentationLayer;
        if (p && p!=m && CATransform3DIsIdentity(m.transform) && CATransform3DIsIdentity(p.transform) &&
            isfinite(m.position.x) && isfinite(m.position.y))
            [map setObject:[NSValue valueWithCGPoint:m.position] forKey:p];
    }];
    return map;
}
static void LPApplySideWrapper(id a,MSBDLPTraceState *s) {
    // Avoid extra UIKit calls for the validated bottom branch.
    if (!s.fixSide && !s.sideCorrections.count) return;
    if (!LPSideActive(s)) { LPReleaseSide(s); return; }
    NSArray *pods=LPArray(a,"_flyingPodViews"),*wraps=LPArray(a,"_flyingPodWrapperViews");
    if (!pods.count || pods.count!=wraps.count) { LPReleaseSide(s); return; }
    if (!s.sideCorrections) s.sideCorrections=[NSMapTable weakToStrongObjectsMapTable];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
        [s.fixedPods enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop){
            if (i>=pods.count) return;
            UIView *v=pods[i],*w=wraps[i];
            if (![v isKindOfClass:UIView.class] || ![w isKindOfClass:UIView.class] ||
                !v.window || v.window!=w.window || w.window.screen!=UIScreen.mainScreen || ![v isDescendantOfView:w]) return;
            CALayer *m=w.layer,*p=m.presentationLayer;
            if (!p || !CATransform3DIsIdentity(m.transform) || !CATransform3DIsIdentity(p.transform)) return;
            NSValue *previous=[s.sideCorrections objectForKey:m];
            CGPoint old=previous?previous.CGPointValue:CGPointZero;
            CATransform3D expected=CATransform3DMakeTranslation(old.x,old.y,0);
            if (!CATransform3DEqualToTransform(m.sublayerTransform,expected) && !CATransform3DIsIdentity(m.sublayerTransform)) return;
            CGPoint model=LPPoint(w,NO),live=LPPoint(w,YES);
            if (!isfinite(model.x)||!isfinite(model.y)||!isfinite(live.x)||!isfinite(live.y) ||
                hypot(live.x-model.x,live.y-model.y)>1.35*hypot(s.sideScreen.width,s.sideScreen.height)) return;
            DMLibraryXY undo=DMLibrarySideWrapperUndo(s.sideScreen.width,s.sideScreen.height,(DMLibraryXY){model.x,model.y},(DMLibraryXY){live.x,live.y},previous!=nil);
            if (!previous && undo.x==0 && undo.y==0) return;
            id<UICoordinateSpace> screen=w.window.screen.coordinateSpace;
            CGPoint base=[screen convertPoint:live toCoordinateSpace:w];
            CGPoint dest=[screen convertPoint:CGPointMake(live.x+undo.x,live.y+undo.y) toCoordinateSpace:w];
            CGPoint local=CGPointMake(dest.x-base.x,dest.y-base.y);
            if (!isfinite(local.x)||!isfinite(local.y)||hypot(local.x,local.y)>2*hypot(s.sideScreen.width,s.sideScreen.height)) return;
            if (previous && hypot(local.x-old.x,local.y-old.y)<.05 && CATransform3DEqualToTransform(m.sublayerTransform,expected)) return;
            m.sublayerTransform=CATransform3DMakeTranslation(local.x,local.y,0);
            [s.sideCorrections setObject:[NSValue valueWithCGPoint:local] forKey:m];
            if (i==0 || i==3 || i==7)
                LPLog(@"side-wrapper a=%u n=%u i=%lu side=%d worldUndo=%.2f,%.2f localUndo=%.2f,%.2f",s.aid,s.turn,(unsigned long)i,s.side,undo.x,undo.y,local.x,local.y);
        }];
    } @finally { [CATransaction commit]; }
    if (s.sideCorrections.count && !s.sideTimedCleanup) {
        s.sideTimedCleanup=YES; unsigned turn=s.turn;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (s.turn==turn) { LPReleaseSide(s); s.sideTimedCleanup=NO; }
        });
    }
}
// The timing probe captured one native CAMatchMoveAnimation per closing
// wrapper, created inside _displayLinkFired and applied on the next frame.
// Edit only the render-side flag of that exact animation before addAnimation.
// No artificial lock, delay, new spring, or presentation-layer write.
static __weak id LPMatchAnimator;
static __weak MSBDLPTraceState *LPMatchState;
static Class LPMatchClass;
static void (*LPMatchAdd0)(id,SEL,CAAnimation *,NSString *);
static BOOL LPBoolType(const char *t) { return t && (t[0]=='B' || t[0]=='c') && !t[1]; }
static BOOL LPBoolGetter(id o,SEL sel) {
    if (![o respondsToSelector:sel]) return NO;
    Method m=class_getInstanceMethod(object_getClass(o),sel);
    if (!m || method_getNumberOfArguments(m)!=2) return NO;
    char *t=method_copyReturnType(m); BOOL ok=LPBoolType(t); free(t); return ok;
}
static BOOL LPBoolSetter(id o,SEL sel) {
    if (![o respondsToSelector:sel]) return NO;
    Method m=class_getInstanceMethod(object_getClass(o),sel);
    if (!m || method_getNumberOfArguments(m)!=3) return NO;
    char *ret=method_copyReturnType(m),*arg=method_copyArgumentType(m,2);
    BOOL ok=ret && !strcmp(ret,"v") && LPBoolType(arg);
    free(ret); free(arg); return ok;
}
static BOOL LPBoolRead(id o,SEL sel) { return ((BOOL(*)(id,SEL))objc_msgSend)(o,sel); }
static void LPBoolWrite(id o,SEL sel,BOOL v) { ((void(*)(id,SEL,BOOL))objc_msgSend)(o,sel,v); }
static NSUInteger LPMatchIndex(id a,MSBDLPTraceState *s,CALayer *l) {
    NSArray *pods=LPArray(a,"_flyingPodViews"),*wraps=LPArray(a,"_flyingPodWrapperViews");
    if (!pods.count || pods.count!=wraps.count) return NSNotFound;
    CALayer *model=l.modelLayer?:l;
    for (NSUInteger i=s.fixedPods.firstIndex;i!=NSNotFound;i=[s.fixedPods indexGreaterThanIndex:i]) {
        if (i>=pods.count) continue;
        UIView *v=pods[i],*w=wraps[i];
        if (![v isKindOfClass:UIView.class] || ![w isKindOfClass:UIView.class] ||
            !v.window || v.window!=w.window || w.window.screen!=UIScreen.mainScreen ||
            ![v isDescendantOfView:w]) continue;
        if (w.layer==l || w.layer==model) {
            if (!CATransform3DIsIdentity(w.layer.transform)) return NSNotFound;
            return i;
        }
    }
    return NSNotFound;
}
static CAAnimation *LPMatchCorrect(CAAnimation *anim,MSBDLPTraceState *s,NSUInteger i,BOOL side) {
    SEL gx=sel_registerName("appliesX"),gy=sel_registerName("appliesY");
    SEL sx=sel_registerName("setAppliesX:"),sy=sel_registerName("setAppliesY:");
    if (!LPBoolGetter(anim,gx)||!LPBoolGetter(anim,gy)||!LPBoolSetter(anim,sx)||(side&&!LPBoolSetter(anim,sy))) {
        LPLog(@"match-skip a=%u n=%u i=%lu reason=axis-abi",s.aid,s.turn,(unsigned long)i); return anim;
    }
    BOOL x=LPBoolRead(anim,gx),y=LPBoolRead(anim,gy);
    DMLibraryMatchAxes flags=DMLibraryMatchAxesForClose(side? s.side:0,x,y);
    CAAnimation *chosen=[anim copy];
    if (!chosen || chosen==anim || object_getClass(chosen)!=LPMatchClass ||
        !LPBoolGetter(chosen,gx)||!LPBoolGetter(chosen,gy)||!LPBoolSetter(chosen,sx)||(side&&!LPBoolSetter(chosen,sy))) {
        LPLog(@"match-skip a=%u n=%u i=%lu reason=copy-abi",s.aid,s.turn,(unsigned long)i); return anim;
    }
    // Confirm the clone retains the source-layer binding and all available flags.
    SEL source=sel_registerName("sourceLayer");
    if ([anim respondsToSelector:source] && [chosen respondsToSelector:source]) {
        Method method=class_getInstanceMethod(object_getClass(anim),source);
        char *t=method?method_copyReturnType(method):NULL;
        BOOL ok=t&&t[0]=='@'&&method_getNumberOfArguments(method)==2; free(t);
        if (ok && ((id(*)(id,SEL))objc_msgSend)(anim,source)!=((id(*)(id,SEL))objc_msgSend)(chosen,source)) {
            LPLog(@"match-skip a=%u n=%u i=%lu reason=source-copy",s.aid,s.turn,(unsigned long)i); return anim;
        }
    }
    SEL rotation=sel_registerName("appliesRotation"),scale=sel_registerName("appliesScale"),target=sel_registerName("targetsSuperlayer");
    SEL preserved[]={rotation,scale,target};
    for (unsigned k=0;k<3;k++) {
        SEL q=preserved[k];
        if (LPBoolGetter(anim,q) && LPBoolGetter(chosen,q) && LPBoolRead(anim,q)!=LPBoolRead(chosen,q)) {
            LPLog(@"match-skip a=%u n=%u i=%lu reason=other-flag-copy",s.aid,s.turn,(unsigned long)i); return anim;
        }
    }
    LPBoolWrite(chosen,sx,flags.x);
    if (side) LPBoolWrite(chosen,sy,flags.y);
    BOOL nx=LPBoolRead(chosen,gx),ny=LPBoolRead(chosen,gy);
    if (nx!=flags.x || ny!=flags.y) {
        LPLog(@"match-skip a=%u n=%u i=%lu reason=axis-readback",s.aid,s.turn,(unsigned long)i); return anim;
    }
    LPLog(@"match-axis a=%u n=%u i=%lu side=%d x=%d->%d y=%d->%d",
        s.aid,s.turn,(unsigned long)i,side?s.side:0,x,nx,y,ny);
    return chosen;
}
static CAAnimation *DMFadeSyncAnimation(CALayer *layer,CAAnimation *anim);
static CAAnimation *DMFolderSideAnimation(CALayer *l,CAAnimation *a,NSString *key);
static void BFDirectObserve(CALayer *l,CAAnimation *a,NSString *key);
static CAAnimation *BFGridMotion(CALayer *l,CAAnimation *a,NSString *key);
static void BFResearchObserve(CALayer *l,CAAnimation *a,NSString *key);
static CAAnimation *BF13BottomMatch(CALayer *l,CAAnimation *a,NSString *key);
static void LPMatchAdd(id layer,SEL sel,CAAnimation *anim,NSString *key) {
    CAAnimation *use=DMFadeSyncAnimation(layer,anim);
    if(use==anim)use=DMFolderSideAnimation(layer,anim,key);
    if (LPEnabled && NSThread.isMainThread && LPMatchAnimator && LPMatchState && LPMatchClass && object_getClass(anim)==LPMatchClass) {
        @try {
            id a=LPMatchAnimator; MSBDLPTraceState *s=LPMatchState;
            BOOL side=LPSideActive(s);
            if (side || LPFixActive(s)) {
                NSUInteger i=LPMatchIndex(a,s,layer);
                if (i!=NSNotFound) use=LPMatchCorrect(anim,s,i,side);
            }
        } @catch(NSException *e) { use=anim; LPLog(@"match-skip reason=exception"); }
    }
    // Preserve native key, duration, callbacks and add exactly once.
    BFDirectObserve(layer,use,key);
    BFResearchObserve(layer,use,key);
    use=BFGridMotion(layer,use,key);
    use=BF13BottomMatch(layer,use,key);
    LPMatchAdd0(layer,sel,use,key);
}
#define LPMatchAllPods(...) do {} while(0)
#define LPSample(...) do {} while(0)
static void (*LPPrep0)(id,SEL,long long,id),(*LPFinish0)(id,SEL,long long,id);
static void (*LPAnim0)(id,SEL,long long,id,id),(*LPTick0)(id,SEL,id);
static CGRect (*LPFrame0)(id,SEL,unsigned long long,id,id);
static CGRect (*LPFrameU0)(id,SEL,unsigned long long,id,id,BOOL);
// Apply exception handling to observation only. Never retry a system call.
#define LP_OBSERVE(...) do { if (LPEnabled && NSThread.isMainThread) { @try { __VA_ARGS__ } @catch (NSException *e) { LPEnabled=NO; LPLog(@"observation stopped"); } } } while(0)
static void LPPrep(id a, SEL sel,long long from,id ctx) {
    LP_OBSERVE(
        MSBDLPTraceState *s=LPState(a); LPReleaseWrapperX(s); LPReleaseSide(s); s.fixSide=NO; s.ctx=LPID(ctx); s.ep=-1; s.queries=0; s.active=NO; s.ticks=0;
        s.stackSide=gDockSideApplied; s.stackOpen=from==0 && LPStackDirectionReady(s.stackSide); s.stackAnchorValid=NO; s.stackClose=NO;
        LPLog(@"prepare a=%u ctx=%u from=%lld",s.aid,s.ctx,from);
        LPDockLog(s.aid,s.turn,"prepare");
    );
    LPPrep0(a,sel,from,ctx);
    LP_OBSERVE(LPSample(a,LPState(a),"prepared",NO););
}
static void LPAnim(id a,SEL sel,long long ep,id ctx,id completion) {
    unsigned turn=0;
    LP_OBSERVE(
        MSBDLPTraceState *s=LPState(a); LPReleaseWrapperX(s); LPReleaseSide(s); s.fixSide=NO; s.sideTimedCleanup=NO; s.sideAlign=NO; s.fixedPods=[NSMutableIndexSet indexSet]; s.timedCleanup=NO; s.turn=s.turn+1; turn=s.turn; s.ctx=LPID(ctx); s.ep=ep;
        s.ticks=0; s.queries=0; s.shifts=0; s.active=YES; s.fixX=NO;
        s.layoutBeside=gLaunchpadLeft; s.tailBottom=NO;
        s.stackClose=ep==0 && LPStackDirectionReady(gDockSideApplied);
        // The real log shows the icon's model position is left and its presentation position
        // is still at the hidden stock position during the native close call.
        if (ep==0 && gTweakOn && gShowFinder && gLaunchpadLeft && !gDockSideApplied) {
            UIView *dock=LPDock,*plate=LPPlate,*icon=DMProbeLibraryIcon();
            UIWindow *win=dock.window;
            if (win && icon.window==win && plate.window==win && [icon isDescendantOfView:dock] &&
                win.screen==UIScreen.mainScreen && !CGRectIsEmpty(LPSlot) && !CGRectIsNull(LPSlot)) {
                CGPoint m=LPPoint(icon,NO),p=LPPoint(icon,YES);
                CGPoint slot=[plate convertPoint:LPMid(LPSlot) toCoordinateSpace:win.screen.coordinateSpace];
                CGFloat width=win.screen.coordinateSpace.bounds.size.width;
                CGFloat tolerance=MIN(width*.12,MAX(24.,icon.bounds.size.width));
                if (fabs(m.x-slot.x)<MAX(4.,tolerance*.25) &&
                    DMLibrarySourceDelta(width,m.x,p.x,p.x,tolerance)!=0) {
                    s.fixX=YES; s.sourceModel=m; s.sourcePresentation=p;
                    s.sourceWidth=width; s.sourceTolerance=tolerance;
                    LPLog(@"fix-ready a=%u n=%u M=%.2f P=%.2f width=%.2f",s.aid,s.turn,m.x,p.x,width);
                }
            }
        }

        // Bottom far-end: native X and Y matching is already correct.
        // Only capture the anchor for the stack shape; never mark fixedPods.
        if (ep==0 && s.stackClose && !s.layoutBeside && !gDockSideApplied) {
            UIView *dock=LPDock,*plate=LPPlate,*icon=DMProbeLibraryIcon();
            UIWindow *win=dock.window;
            if (win && icon.window==win && plate.window==win && [icon isDescendantOfView:dock] &&
                win.screen==UIScreen.mainScreen && !CGRectIsEmpty(LPSlot) && !CGRectIsNull(LPSlot)) {
                CGPoint m=LPPoint(icon,NO),p=LPPoint(icon,YES);
                CGPoint slot=[plate convertPoint:LPMid(LPSlot) toCoordinateSpace:win.screen.coordinateSpace];
                CGSize z=win.screen.coordinateSpace.bounds.size;
                CGFloat tol=MIN(MIN(z.width,z.height)*.12,MAX(24.,icon.bounds.size.width));
                if (hypot(m.x-slot.x,m.y-slot.y)<MAX(4.,tol*.25) &&
                    DMLibraryBottomTailSafe(z.width,z.height,(DMLibraryXY){m.x,m.y},(DMLibraryXY){p.x,p.y},tol)) {
                    s.tailBottom=YES; s.sourcePresentation=p; s.sourceTolerance=tol;
                    LPLog(@"tail-bottom-ready a=%u n=%u M=%.2f,%.2f P=%.2f,%.2f",s.aid,s.turn,m.x,m.y,p.x,p.y);
                }
            }
        }

        if (ep==0 && gTweakOn && gShowFinder && (gDockSideApplied==1 || gDockSideApplied==2)) {
            UIView *dock=LPDock,*plate=LPPlate,*icon=DMProbeLibraryIcon();
            UIWindow *win=dock.window;
            if (win && icon.window==win && plate.window==win && [icon isDescendantOfView:dock] &&
                win.screen==UIScreen.mainScreen && !CGRectIsEmpty(LPSlot) && !CGRectIsNull(LPSlot)) {
                CGPoint m=LPPoint(icon,NO),p=LPPoint(icon,YES);
                CGPoint slot=[plate convertPoint:LPMid(LPSlot) toCoordinateSpace:win.screen.coordinateSpace];
                CGSize z=win.screen.coordinateSpace.bounds.size;
                CGFloat tol=MIN(MIN(z.width,z.height)*.12,MAX(24.,MAX(icon.bounds.size.height,icon.bounds.size.width)));
                DMLibraryXY d=DMLibrarySideDeltaForLayout(gDockSideApplied,s.layoutBeside,z.width,z.height,(DMLibraryXY){m.x,m.y},(DMLibraryXY){p.x,p.y},(DMLibraryXY){p.x,p.y},tol);
                if (hypot(m.x-slot.x,m.y-slot.y)<MAX(4.,tol*.25) && (d.x!=0 || d.y!=0)) {
                    s.fixSide=YES; s.side=gDockSideApplied; s.sideScreen=z;
                    // The Dock host is quarter-turned (Left) or transposed (Right),
                    // while the actual library icon has a compensating content turn.
                    // Its original source-frame mini-pod offsets do not include that
                    // inverse. Verify the exact installed transforms before aligning.
                    s.sideAlign=DMDockSideInHost(icon) && MSBDDockSideIconTurnSide(icon)==s.side &&
                        gDockSideHost && CGAffineTransformEqualToTransform(gDockSideHost.transform,MSBDDockSideHostTransform(s.side));
                    LPLog(@"landing-ready a=%u n=%u side=%d aligned=%d",s.aid,s.turn,s.side,s.sideAlign);
                    s.sourceModel=m; s.sourcePresentation=p; s.sourceTolerance=tol;
                    LPLog(@"side-ready a=%u n=%u side=%d M=%.2f,%.2f P=%.2f,%.2f",s.aid,s.turn,s.side,m.x,m.y,p.x,p.y);
                }
            }
        }
        LPLog(@"animate a=%u n=%u ctx=%u to=%lld",s.aid,s.turn,s.ctx,ep);
        LPDockLog(s.aid,turn,"before"); LPSample(a,s,"before",NO);
    );
    id matchPrev=LPMatchAnimator; MSBDLPTraceState *statePrev=LPMatchState;
    LP_OBSERVE(LPMatchAnimator=a; LPMatchState=[LPStates objectForKey:a];);
    @try { LPAnim0(a,sel,ep,ctx,completion); } @finally { LPMatchAnimator=matchPrev; LPMatchState=statePrev; }
    LP_OBSERVE(MSBDLPTraceState *s=LPState(a); if (turn==s.turn && s.active) {
        LPSample(a,s,"after",NO); LPDockLog(s.aid,turn,"after");
    });
}
static void LPTick(id a,SEL sel,id link) {
    NSMapTable *prev=LPPositionScope,*sidePrev=LPSidePositionScope;
    unsigned previousHits=LPPositionHits;
    LP_OBSERVE(LPPositionScope=LPWrapperMap(a,[LPStates objectForKey:a]); if (gDockSideApplied) LPSidePositionScope=LPSideWrapperMap(a,[LPStates objectForKey:a]););
    id matchPrev=LPMatchAnimator; MSBDLPTraceState *statePrev=LPMatchState;
    LP_OBSERVE(LPMatchAnimator=a; LPMatchState=[LPStates objectForKey:a];);
    @try { LPTick0(a,sel,link); } @finally { LPPositionScope=prev; LPSidePositionScope=sidePrev; LPMatchAnimator=matchPrev; LPMatchState=statePrev; }
    LP_OBSERVE(MSBDLPTraceState *s=[LPStates objectForKey:a];
        if (LPPositionHits!=previousHits)
            LPLog(@"fix-setter a=%u n=%u hits=%u",s.aid,s.turn,LPPositionHits-previousHits);
        LPApplyWrapperX(a,s); LPApplySideWrapper(a,s);
        @try {LPMatchAllPods(a,s);} @catch (NSException *e) {}
        if (s.active && s.ticks<120) { s.ticks++; LPSample(a,s,"tick",YES); }
    );
}
static void LPFinish(id a,SEL sel,long long ep,id ctx) {
    LP_OBSERVE(MSBDLPTraceState *s=LPState(a);
        LPLog(@"finalize a=%u n=%u ctx=%u ep=%lld",s.aid,s.turn,LPID(ctx),ep);
        if (s.ep==ep && s.ctx==LPID(ctx)) {
            LPSample(a,s,"finish",NO); LPDockLog(s.aid,s.turn,"finish"); s.active=NO;
        }
    );
    LPFinish0(a,sel,ep,ctx);
    LP_OBSERVE(MSBDLPTraceState *s=[LPStates objectForKey:a]; if (!s.active) { LPReleaseWrapperX(s); LPReleaseSide(s); });
}
// Preserve the same state-creation and query-count behaviour of the
// sampled source call; omit only conversions and formatting for logging.
static void LPSrc(id a,unsigned long long i,id space,id ctx,int flag,CGRect r) {
    if(i!=0&&i!=3&&i!=7)return;
    MSBDLPTraceState *s=LPState(a);
    if(s.queries<60)s.queries++;
}
static CGRect LPFrame(id a,SEL c,unsigned long long i,id space,id ctx) {
    CGRect r=LPFrame0(a,c,i,space,ctx);
    LP_OBSERVE(LPSrc(a,i,space,ctx,-1,r);); return r;
}
static CGRect LPFrameU(id a,SEL c,unsigned long long i,id space,id ctx,BOOL u) {
    CGRect r=LPFrameU0(a,c,i,space,ctx,u);
    LP_OBSERVE(LPSrc(a,i,space,ctx,(int)u,r););
    // Only the actual coordinate-space/unscaled variant supplies the screen target.
    // Leave normalized local tile rectangles and opens completely unchanged.
    if (!LPEnabled || !NSThread.isMainThread || !u || ![space isKindOfClass:UIView.class] ||
        ![NSStringFromClass([space class]) isEqualToString:@"SBFTouchPassThroughView"] ||
        ((UIView *)space).window.screen!=UIScreen.mainScreen || CGRectIsEmpty(r) ||
        CGRectIsNull(r) || CGRectIsInfinite(r)) return r;
    @try {
        MSBDLPTraceState *s=[LPStates objectForKey:a];

        // Native opening supplies index zero first in the true screen space.
        // Anchor the three small back-pods to the same direction as their
        // static backgrounds, leaving the left-side lib6 opening unchanged.
        if (s.stackOpen && s.ep==-1 && s.stackSide==gDockSideApplied && LPStackDirectionReady(s.stackSide)) {
            UIView *sv=space; id<UICoordinateSpace> screen=UIScreen.mainScreen.coordinateSpace;
            CGPoint q=[sv convertPoint:LPMid(r) toCoordinateSpace:screen];
            if (i==0 && isfinite(q.x)&&isfinite(q.y)) {
                s.stackAnchor=q; s.stackAnchorValid=YES;
            }
            if (s.stackAnchorValid && i>=1 && i<=3) {
                DMLibraryXY v=DMLibraryStackTarget(s.stackSide,
                    i,(DMLibraryXY){s.stackAnchor.x,s.stackAnchor.y},(DMLibraryXY){q.x,q.y},32.);
                if (isfinite(v.x)&&isfinite(v.y)) {
                    CGPoint p=[screen convertPoint:CGPointMake(v.x,v.y) toCoordinateSpace:sv],m=LPMid(r);
                    LPLog(@"direction-open i=%llu side=%d raw=%.2f,%.2f result=%.2f,%.2f",i,s.stackSide,q.x,q.y,v.x,v.y);
                    if (isfinite(p.x)&&isfinite(p.y)) return CGRectOffset(r,p.x-m.x,p.y-m.y);
                }
            }
        }

        // The source hook must run before fixedPods is populated, so its
        // eligibility check does not require fixedPods.count.
        if (s.active && s.ep==0 && s.fixSide && gTweakOn && s.layoutBeside==gLaunchpadLeft && gShowFinder &&
            s.side==gDockSideApplied && CGSizeEqualToSize(UIScreen.mainScreen.coordinateSpace.bounds.size,s.sideScreen)) {
            UIView *spaceView=space; id<UICoordinateSpace> screen=UIScreen.mainScreen.coordinateSpace;
            CGPoint q=[spaceView convertPoint:LPMid(r) toCoordinateSpace:screen];
            DMLibraryXY d=DMLibrarySideDeltaForLayout(s.side,s.layoutBeside,s.sideScreen.width,s.sideScreen.height,
                (DMLibraryXY){s.sourceModel.x,s.sourceModel.y},(DMLibraryXY){s.sourcePresentation.x,s.sourcePresentation.y},
                (DMLibraryXY){q.x,q.y},s.sourceTolerance);
            if (d.x==0 && d.y==0) return r;
            CGPoint landing=CGPointMake(q.x+d.x,q.y+d.y);
            if (s.sideAlign) {
                DMLibraryXY revised=DMLibrarySideLanding(s.side,(DMLibraryXY){s.sourceModel.x,s.sourceModel.y},
                    (DMLibraryXY){s.sourcePresentation.x,s.sourcePresentation.y},(DMLibraryXY){q.x,q.y},s.sourceTolerance);
                if (isfinite(revised.x) && isfinite(revised.y)) {
                    CGPoint old=landing;
                    landing=CGPointMake(revised.x,revised.y);
                    if (hypot(landing.x-old.x,landing.y-old.y)>.01)
                        LPLog(@"landing-align a=%u n=%u i=%llu side=%d old=%.2f,%.2f revised=%.2f,%.2f",s.aid,s.turn,i,s.side,old.x,old.y,landing.x,landing.y);
                }
            }
            if (s.stackClose && s.side==2 && LPStackDirectionReady(2)) {
                DMLibraryXY v=DMLibraryStackTarget(2,i,
                    (DMLibraryXY){s.sourcePresentation.x,s.sourcePresentation.y},(DMLibraryXY){q.x,q.y},s.sourceTolerance);
                if (isfinite(v.x)&&isfinite(v.y)) {
                    landing=CGPointMake(s.sourceModel.x+v.x-s.sourcePresentation.x,
                                        s.sourceModel.y+v.y-s.sourcePresentation.y);
                    LPLog(@"direction-close i=%llu side=2 result=%.2f,%.2f",i,landing.x,landing.y);
                }
            }
            CGPoint target=[screen convertPoint:landing toCoordinateSpace:spaceView];
            CGPoint mid=LPMid(r);
            if (!isfinite(target.x)||!isfinite(target.y)) return r;
            CGRect corrected=CGRectOffset(r,target.x-mid.x,target.y-mid.y);
            if (i<64) [s.fixedPods addIndex:(NSUInteger)i];
            LPLog(@"side-source a=%u n=%u i=%llu side=%d xy=%.2f,%.2f->%.2f,%.2f",s.aid,s.turn,i,s.side,q.x,q.y,landing.x,landing.y);
            return corrected;
        }
        // Shape-only far-end bottom close, preserving native match-move.
        if (s.active && s.ep==0 && s.tailBottom && !gLaunchpadLeft &&
            !gDockSideApplied && LPStackDirectionReady(0)) {
            UIView *sv=space; id<UICoordinateSpace> screen=UIScreen.mainScreen.coordinateSpace;
            CGPoint q=[sv convertPoint:LPMid(r) toCoordinateSpace:screen];
            DMLibraryXY v=DMLibraryStackTarget(0,i,
                (DMLibraryXY){s.sourcePresentation.x,s.sourcePresentation.y},(DMLibraryXY){q.x,q.y},s.sourceTolerance);
            if (isfinite(v.x)&&isfinite(v.y)) {
                CGPoint p=[screen convertPoint:CGPointMake(v.x,v.y) toCoordinateSpace:sv],m=LPMid(r);
                if (isfinite(p.x)&&isfinite(p.y)) {
                    LPLog(@"tail-bottom-shape i=%llu raw=%.2f,%.2f result=%.2f,%.2f",i,q.x,q.y,v.x,v.y);
                    return CGRectOffset(r,p.x-m.x,p.y-m.y);
                }
            }
            return r;
        }
        if (!s.active || s.ep!=0 || !s.fixX || !gTweakOn || !gLaunchpadLeft || !gShowFinder || gDockSideApplied) return r;
        UIView *spaceView=space; id<UICoordinateSpace> screen=UIScreen.mainScreen.coordinateSpace;
        CGPoint q=[spaceView convertPoint:LPMid(r) toCoordinateSpace:screen];
        double dx=DMLibrarySourceDelta(s.sourceWidth,s.sourceModel.x,s.sourcePresentation.x,q.x,s.sourceTolerance);
        if (dx==0) return r;
        CGPoint landing=CGPointMake(q.x+dx,q.y);
        BOOL directionChanged=NO;
        if (s.stackClose && LPStackDirectionReady(0)) {
            DMLibraryXY v=DMLibraryStackTarget(0,i,
                (DMLibraryXY){s.sourcePresentation.x,s.sourcePresentation.y},(DMLibraryXY){q.x,q.y},s.sourceTolerance);
            if (isfinite(v.x)&&isfinite(v.y)) {
                landing=CGPointMake(v.x+dx,v.y); directionChanged=YES;
                LPLog(@"direction-close i=%llu side=0 result=%.2f,%.2f",i,landing.x,landing.y);
            }
        }
        CGPoint target=[screen convertPoint:landing toCoordinateSpace:spaceView];
        CGPoint mid=LPMid(r);
        if (!isfinite(target.x) || !isfinite(target.y) || (!directionChanged && fabs(target.y-mid.y)>1.)) return r;
        CGRect corrected=CGRectOffset(r,target.x-mid.x,directionChanged?target.y-mid.y:0);
        if (i<64) [s.fixedPods addIndex:(NSUInteger)i];
        LPLog(@"fix-source a=%u n=%u i=%llu x=%.2f->%.2f dx=%.2f",s.aid,s.turn,i,q.x,landing.x,dx);
        return corrected;
    } @catch (NSException *e) { return r; }
}
#undef LP_OBSERVE
static void LPInstall(void) {
    if (!NSThread.isMainThread || LPInstallAttempted) return;
    NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
    if (v.majorVersion!=17 || v.minorVersion!=1 || v.patchVersion!=1 ||
        ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    LPInstallAttempted=YES;
    LPLog(@"start home=fix1 iPadOS=17.1.1");
    Class cls=objc_getClass("SBHLibraryZoomAnimator");
    if (!cls) {LPLog(@"missing animator"); return;}
    struct Hook { const char *name,*type; IMP replacement; IMP *original; BOOL ok; };
#define LP_ENTRY(name,sig,fun) {name,sig,(IMP)fun,(IMP *)&fun##0,NO}
    struct Hook h[]={
        LP_ENTRY("prepareToAnimateFromEndpoint:withContext:","v32@0:8q16@24",LPPrep),
        LP_ENTRY("animateToEndpoint:withContext:completion:","v40@0:8q16@24@?32",LPAnim),
        LP_ENTRY("finalizeAnimationAtEndpoint:withContext:","v32@0:8q16@24",LPFinish),
        LP_ENTRY("_displayLinkFired:","v24@0:8@16",LPTick),
        LP_ENTRY("_sourceFrameForPodViewAtIndex:inCoordinateSpace:withContext:","{CGRect={CGPoint=dd}{CGSize=dd}}40@0:8Q16@24@32",LPFrame),
        LP_ENTRY("_sourceFrameForPodViewAtIndex:inCoordinateSpace:withContext:forUnscaledPositioning:","{CGRect={CGPoint=dd}{CGSize=dd}}44@0:8Q16@24@32B40",LPFrameU)
    };
#undef LP_ENTRY
    for (unsigned i=0;i<sizeof(h)/sizeof(h[0]);i++) {
        Method m=class_getInstanceMethod(cls,sel_registerName(h[i].name));
        const char *type=m?method_getTypeEncoding(m):NULL;
        h[i].ok=type && !strcmp(type,h[i].type);
        LPLog(@"abi method=%s match=%d actual=%s",h[i].name,h[i].ok,type?:"missing");
    }
    if (!h[0].ok || !h[1].ok || !h[2].ok || !h[3].ok) { LPLog(@"incompatible lifecycle; no hooks"); return; }
    LPStates=[NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    LPIDs=[NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    for (unsigned i=0;i<sizeof(h)/sizeof(h[0]);i++) if (h[i].ok)
        MSHookMessageEx(cls,sel_registerName(h[i].name),h[i].replacement,h[i].original);
    LPMatchClass=objc_getClass("CAMatchMoveAnimation");
    Method add=class_getInstanceMethod(CALayer.class,@selector(addAnimation:forKey:));
    const char *addType=add?method_getTypeEncoding(add):NULL;
    if (LPMatchClass && addType && !strcmp(addType,"v32@0:8@16@24")) {
        MSHookMessageEx(CALayer.class,@selector(addAnimation:forKey:),(IMP)LPMatchAdd,(IMP *)&LPMatchAdd0);
        LPLog(@"match-hook ready");
    } else LPLog(@"match-hook skipped; lib3 fallback retained");
    Method pos=class_getInstanceMethod(CALayer.class,@selector(setPosition:));
    const char *posType=pos?method_getTypeEncoding(pos):NULL;
    if (posType && !strcmp(posType,"v32@0:8{CGPoint=dd}16")) {
        MSHookMessageEx(CALayer.class,@selector(setPosition:),(IMP)LPPosition,(IMP *)&LPPosition0);
        LPLog(@"position setter hook ready");
    } else LPLog(@"position setter ABI skipped; fallback only");
    LPEnabled=YES; LPLog(@"ready");
    if (h[5].ok) LPStackInstall();
}
