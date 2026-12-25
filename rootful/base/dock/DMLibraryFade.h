#pragma once
#include "DMLibraryFadeGate.h"
#include "DMLibraryFadeVisual.h"
#include "DMLibraryFadeBackground.h"
#include <dlfcn.h>
#import <substrate.h>
// Native fade experiment, isolated to the main iPad modal library presenter.
// Do not modify the user's accessibility preferences, the native icon flight,
// category transition, the actual UI, or any animation outside this call.
static unsigned DMFadeDepth;
static BOOL DMFadeReady;
static unsigned DMFadeQueries;
static Class DMFadeClass;
static BOOL (*DMFadeReduce0)(void);
static BOOL (*DMFadeCross0)(void);
static BOOL DMFadeScope(void) { return NSThread.isMainThread && DMFadeReady && DMFadeDepth; }
static BOOL DMFadeReduce(void) {
    if (BFLaunchFadeQuery()) return YES;
    if (DMFadeScope()) { DMFadeQueries++; return YES; }
    return DMFadeReduce0?DMFadeReduce0():NO;
}
static BOOL DMFadeCross(void) {
    if (BFLaunchFadeQuery()) return YES;
    if (DMFadeScope()) { DMFadeQueries++; return YES; }
    return DMFadeCross0?DMFadeCross0():NO;
}
static BOOL DMFadeWant(id self,BOOL animated) {
    if (!DMFadeReady || !gTweakOn || !gLaunchpadIcon || !NSThread.isMainThread || !animated) return NO;
    UIView *icon=DMProbeLibraryIcon();
    return DMLibraryFadeEligible(gTweakOn,gLaunchpadIcon,
        icon && icon.window.screen==UIScreen.mainScreen && self==DMLibraryPresenter(),1,animated,DMFadeReady);
}
typedef void (*DMFadeTransitionIMP)(id,SEL,BOOL,id);
static DMFadeTransitionIMP DMFadePresent0,DMFadeDismiss0,DMFadeDismissAlt0,DMFadeToggle0;
static void DMFadeCall(DMFadeTransitionIMP orig,id self,SEL cmd,BOOL animated,id completion) {
    BOOL want=DMFadeWant(self,animated);
    if (!want) { orig(self,cmd,animated,completion); return; }
    if (cmd==sel_registerName("presentLibraryWithAnimation:completion:") ||
        (cmd==sel_registerName("toggleLibraryPresentedInForegroundWithAnimation:completion:") &&
        LPBoolGetter(self,sel_registerName("isPresentingLibrary"))&&!LPBoolRead(self,sel_registerName("isPresentingLibrary")))) {
        DMFadeReserveBegin();
    }
    unsigned prior=DMFadeDepth,queries=DMFadeQueries;
    DMFadeDepth=prior+1;
    LPLog(@"fade-scope begin method=%@ classic=%d beside=%d side=%d",NSStringFromSelector(cmd),gLaunchpadClassic,gLaunchpadLeft,gDockSideApplied);
    @try { orig(self,cmd,animated,completion); }
    @finally {
        DMFadeDepth=prior;
        LPLog(@"fade-scope end method=%@ accessibilityQueries=%u",NSStringFromSelector(cmd),DMFadeQueries-queries);
    }
}
static void DMFadePresent(id a,SEL c,BOOL b,id k) { DMFadeCall(DMFadePresent0,a,c,b,k); }
static void DMFadeDismiss(id a,SEL c,BOOL b,id k) { DMFadeCall(DMFadeDismiss0,a,c,b,k); }
static void DMFadeDismissAlt(id a,SEL c,BOOL b,id k) { DMFadeCall(DMFadeDismissAlt0,a,c,b,k); }
static void DMFadeToggle(id a,SEL c,BOOL b,id k) { DMFadeCall(DMFadeToggle0,a,c,b,k); }
// Matches the public-to-runtime transition-delegate protocol. Do not replace
// an animator with a guessed initializer; ask native selection to choose.
static id (*DMFadeAnimator0)(id,SEL,id);
static id DMFadeAnimator(id self,SEL cmd,id transition) {
    BOOL want=DMFadeWant(self,YES);
    if (!want) return DMFadeAnimator0(self,cmd,transition);
    unsigned prior=DMFadeDepth,queries=DMFadeQueries; DMFadeDepth=prior+1;
    id result=nil;
    @try { result=DMFadeAnimator0(self,cmd,transition); }
    @finally { DMFadeDepth=prior; }
    if(result && object_getClass(result)!=DMFadeClass)DMFadeReserveEnd();
    LPLog(@"fade-selection class=%@ queries=%u",NSStringFromClass([result class]),DMFadeQueries-queries);
    return result;
}
static void (*DMFadePrep0)(id,SEL,long long,id);
static void (*DMFadeAnim0)(id,SEL,long long,id,id);
static void (*DMFadeFinish0)(id,SEL,long long,id);
static BOOL DMFadeMotionWanted(id x,long long e) {
    UIView *icon=DMProbeLibraryIcon();
    return NSThread.isMainThread&&DMFadeMotionGate(gTweakOn,gLaunchpadIcon,icon.window.screen==UIScreen.mainScreen,(int)e,DMFadeAnimated(x));
}
static void DMFadePrep(id a,SEL c,long long e,id x) {
    if (NSThread.isMainThread && gLaunchpadIcon) LPLog(@"fade-native prepare ep=%lld",e);
    if(NSThread.isMainThread&&gTweakOn&&gLaunchpadIcon){
        @try {if(e==0) DMFadeReserveBegin();DMFadeBGPrepare(a,x,e);} @catch(NSException *ex) {DMFadeBGEnd();}
    }
    DMFadePrep0(a,c,e,x);
}
static void DMFadeAnim(id a,SEL c,long long e,id x,id k) {
    if (NSThread.isMainThread && gLaunchpadIcon) LPLog(@"fade-native animate ep=%lld",e);
    MSBDLaunchpadScaleState *s=nil;unsigned turn=0;
    if(DMFadeMotionWanted(x,e)){
        @try {s=DMFadeScaleState(a);s.active=YES;turn=++s.turn;} @catch(NSException *ex){}
    }
    if(NSThread.isMainThread) { @try {DMFadeBGStart(a,x,e);} @catch(NSException *ex){DMFadeBGEnd();} }
    @try {DMFadeAnim0(a,c,e,x,k);} @finally {if(NSThread.isMainThread)DMFadeBGEnd();}
    if(s && turn==s.turn && s.active){
        @try {DMFadeScaleApply(a,x,e,turn);} @catch(NSException *ex){DMFadeScaleClear(s);LPLog(@"fade-scale exception");}
    }
}
static void DMFadeFinish(id a,SEL c,long long e,id x) {
    if (NSThread.isMainThread && gLaunchpadIcon) LPLog(@"fade-native finish ep=%lld",e);
    // Capture while the reference is still valid, before native finalization.
    if(NSThread.isMainThread&&gTweakOn&&gLaunchpadIcon&&e==1) { @try {DMFadeBGCapture(a,x);} @catch(NSException *ex){} }
    DMFadeFinish0(a,c,e,x);
    if(NSThread.isMainThread){DMFadeScaleClear([DMFadeScaleStates objectForKey:a]);if(e==0){DMFadeReserveEnd();DMFadeBGStableLayer=nil;DMFadeBGStableMatrix=nil;DMFadeBGEnd();}}
}
static BOOL DMFadeHook(Class k,const char *name,const char *sig,IMP replacement,IMP *orig) {
    SEL sel=sel_registerName(name); Method m=k?class_getInstanceMethod(k,sel):NULL;
    const char *t=m?method_getTypeEncoding(m):NULL;
    BOOL ok=t&&!strcmp(t,sig);
    LPLog(@"fade-abi class=%@ method=%s match=%d actual=%s",NSStringFromClass(k),name,ok,t?: "missing");
    if(ok) MSHookMessageEx(k,sel,replacement,orig);
    return ok&&*orig;
}
static void DMFadeLogInterface(Class k) {
    if (!k) return;
    unsigned n=0; Method *m=class_copyMethodList(k,&n);
    for(unsigned i=0;i<n && i<256;i++){
        const char *s=sel_getName(method_getName(m[i]));
        if (strcasestr(s,"animat")||strcasestr(s,"fade")||strcasestr(s,"motion")||strcasestr(s,"transition")||strcasestr(s,"init"))
            LPLog(@"fade-interface class=%@ selector=%s type=%s",NSStringFromClass(k),s,method_getTypeEncoding(m[i]));
    }
    free(m);
}
static void DMFadeInstall(void) {
    NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
    if (!LPEnabled || v.majorVersion!=17||v.minorVersion!=1||v.patchVersion!=1||!NSThread.isMainThread) return;
    Class pr=objc_getClass("SBHModalLibraryPresenter");
    DMFadeClass=objc_getClass("SBHLibraryFadeAnimator");
    if (!pr||!DMFadeClass) {LPLog(@"fade-install unavailable presenter=%d native=%d",pr!=Nil,DMFadeClass!=Nil);return;}
    DMFadeLogInterface(pr); DMFadeLogInterface(DMFadeClass);
    // Verify the exact native transition lifecycle before enabling selection.
    BOOL a=DMFadeHook(DMFadeClass,"prepareToAnimateFromEndpoint:withContext:","v32@0:8q16@24",(IMP)DMFadePrep,(IMP *)&DMFadePrep0);
    BOOL b=DMFadeHook(DMFadeClass,"animateToEndpoint:withContext:completion:","v40@0:8q16@24@?32",(IMP)DMFadeAnim,(IMP *)&DMFadeAnim0);
    BOOL c=DMFadeHook(DMFadeClass,"finalizeAnimationAtEndpoint:withContext:","v32@0:8q16@24",(IMP)DMFadeFinish,(IMP *)&DMFadeFinish0);
    if (!(a&&b&&c)) {LPLog(@"fade-install native lifecycle unavailable");return;}
    void *rm=dlsym(RTLD_DEFAULT,"UIAccessibilityIsReduceMotionEnabled"),*cf=dlsym(RTLD_DEFAULT,"UIAccessibilityPrefersCrossFadeTransitions");
    if (!rm||!cf) {LPLog(@"fade-install accessibility query unavailable");return;}
    MSHookFunction(rm,(void *)DMFadeReduce,(void **)&DMFadeReduce0);
    MSHookFunction(cf,(void *)DMFadeCross,(void **)&DMFadeCross0);
    if (!DMFadeReduce0||!DMFadeCross0) {LPLog(@"fade-install accessibility original unavailable");return;}
    BOOL pick=DMFadeHook(pr,"animatorForTransition:","@24@0:8@16",(IMP)DMFadeAnimator,(IMP *)&DMFadeAnimator0);
    BOOL open=DMFadeHook(pr,"presentLibraryWithAnimation:completion:","v28@0:8B16@?20",(IMP)DMFadePresent,(IMP *)&DMFadePresent0);
    BOOL close=DMFadeHook(pr,"dismissLibraryWithAnimation:completion:","v28@0:8B16@?20",(IMP)DMFadeDismiss,(IMP *)&DMFadeDismiss0);
    BOOL alt=DMFadeHook(pr,"dismissLibraryAnimated:completion:","v28@0:8B16@?20",(IMP)DMFadeDismissAlt,(IMP *)&DMFadeDismissAlt0);
    BOOL toggle=DMFadeHook(pr,"toggleLibraryPresentedInForegroundWithAnimation:completion:","v28@0:8B16@?20",(IMP)DMFadeToggle,(IMP *)&DMFadeToggle0);
    DMFadeReady=pick||(open&&(close||alt||toggle))||toggle;
    LPLog(@"fade-install ready=%d picker=%d open=%d close=%d alternate=%d toggle=%d",DMFadeReady,pick,open,close,alt,toggle);
}
