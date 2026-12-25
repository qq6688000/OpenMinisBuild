#pragma once
// Synchronize the real MTMaterialView's native opacity-color-matrix spring
// with the foreground's native spring. No wallpaper snapshots, no new blur
// view, no model property override. Slow close only, same selected animator.
static __weak CALayer *DMFadeBGStableLayer,*DMFadeBGScopeLayer,*DMFadeFGScopeLayer;
static NSValue *DMFadeBGStableMatrix,*DMFadeBGFrom;
static CASpringAnimation *DMFadeFGSpring;
static BOOL DMFadeBGSlowClose,DMFadeBGScope;
static NSString *const DMFadeBGKeyPath=@"filters.opacityColorMatrix.inputColorMatrix";
static double DMFadeMatrixAlpha(id value) {
    if(![value isKindOfClass:NSValue.class])return NAN;
    const char *t=[(NSValue *)value objCType];
    if(!t||t[0]!='{')return NAN;
    NSUInteger n=0;NSGetSizeAndAlignment(t,&n,NULL);
    if(n==20*sizeof(float)){
        float v[20];[(NSValue *)value getValue:v size:sizeof(v)];
        for(int i=0;i<20;i++)if(!isfinite(v[i])||fabs(v[i])>32.)return NAN;
        return v[18];
    }
    if(n==20*sizeof(double)){
        double v[20];[(NSValue *)value getValue:v size:sizeof(v)];
        for(int i=0;i<20;i++)if(!isfinite(v[i])||fabs(v[i])>32.)return NAN;
        return v[18];
    }
    return NAN;
}
static NSValue *DMFadeBGMatrix(CALayer *l) {
    if(!l)return nil;
    for(id f in l.filters) {
        id name=DMFadeObject(f,"name");
        if(![name isKindOfClass:NSString.class]||![name isEqual:@"opacityColorMatrix"])continue;
        @try {id v=[f valueForKey:@"inputColorMatrix"];double a=DMFadeMatrixAlpha(v);if(isfinite(a)&&a>=0&&a<=1.2)return v;}
        @catch(NSException *e){}
    }
    return nil;
}
static UIView *DMFadeBGOf(id a,id ctx){
    UIView *bg=DMFadeView(DMFadePresentation(ctx,a),"backgroundView");
    if(!bg||!bg.window||bg.window.screen!=UIScreen.mainScreen||![NSStringFromClass(bg.class) isEqual:@"MTMaterialView"])return nil;
    return bg;
}
static void DMFadeBGCapture(id a,id x) {
    UIView *v=DMFadeBGOf(a,x); CALayer *l=v.layer;
    NSValue *m=DMFadeBGMatrix(l);double alpha=DMFadeMatrixAlpha(m);
    DMFadeBGStableLayer=nil;DMFadeBGStableMatrix=nil;
    if(isfinite(alpha)&&alpha>.1){DMFadeBGStableLayer=l;DMFadeBGStableMatrix=[m copy];}
    LPLog(@"fade-bg stable model=%.4f type=%s",alpha,m?m.objCType:"missing");
}
static void DMFadeBGPrepare(id a,id x,long long e) {
    DMFadeBGSlowClose=NO;DMFadeBGFrom=nil;
    if(e!=1||!gTweakOn||!gLaunchpadIcon||!NSThread.isMainThread)return;
    UIView *v=DMFadeBGOf(a,x);CALayer *l=v.layer;NSValue *m=DMFadeBGMatrix(l);
    double before=DMFadeMatrixAlpha(m),saved=DMFadeMatrixAlpha(DMFadeBGStableMatrix);
    if(l&&l==DMFadeBGStableLayer&&DMFadeBGStableMatrix&&isfinite(saved)&&saved>.1)
        DMFadeBGFrom=DMFadeBGStableMatrix;
    else if(isfinite(before)&&before>.1) DMFadeBGFrom=m;
    DMFadeBGSlowClose=(DMFadeBGFrom!=nil);
    LPLog(@"fade-bg prepare slow=%d before=%.4f saved=%.4f chosen=%.4f presFilters=%lu",DMFadeBGSlowClose,before,saved,DMFadeMatrixAlpha(DMFadeBGFrom),(unsigned long)l.presentationLayer.filters.count);
}
static void DMFadeBGStart(id a,id x,long long e) {
    DMFadeBGScope=NO;DMFadeBGScopeLayer=nil;DMFadeFGScopeLayer=nil;DMFadeFGSpring=nil;
    if(e!=0||!DMFadeBGSlowClose||!DMFadeBGFrom||!gLaunchpadIcon||!gTweakOn)return;
    UIView *bg=DMFadeBGOf(a,x),*fg=DMFadeView(DMFadePresentation(x,a),"libraryView");
    if(!bg||!fg||fg.window!=bg.window||fg==bg)return;
    DMFadeBGScopeLayer=bg.layer;DMFadeFGScopeLayer=fg.layer;DMFadeBGScope=YES;
}
static void DMFadeBGEnd(void){DMFadeBGScope=NO;DMFadeBGScopeLayer=nil;DMFadeFGScopeLayer=nil;DMFadeFGSpring=nil;DMFadeBGSlowClose=NO;DMFadeBGFrom=nil;}
static CAAnimation *DMFadeSyncAnimation(CALayer *l,CAAnimation *anim) {
    if(!NSThread.isMainThread||!DMFadeBGScope||![anim isKindOfClass:CASpringAnimation.class])return anim;
    @try{
        CASpringAnimation *s=(CASpringAnimation *)anim;
        if(l==DMFadeFGScopeLayer&&[s.keyPath isEqual:@"opacity"]&&s.duration>.1&&s.duration<1.5){
            DMFadeFGSpring=[s copy];return anim;
        }
        if(l!=DMFadeBGScopeLayer||![s.keyPath isEqual:DMFadeBGKeyPath]||!DMFadeFGSpring)return anim;
        double stable=DMFadeMatrixAlpha(DMFadeBGFrom),from=DMFadeMatrixAlpha(s.fromValue),to=DMFadeMatrixAlpha(s.toValue);
        if(!isfinite(stable)||stable<=.1||stable>1.2|| (isfinite(to)&&to>stable+.02))return anim;
        if(s.fromValue&&(![s.fromValue isKindOfClass:NSValue.class]||strcmp([(NSValue *)s.fromValue objCType],DMFadeBGFrom.objCType))) {
            LPLog(@"fade-bg skip incompatible from type=%s stable=%s",[s.fromValue isKindOfClass:NSValue.class]?[(NSValue*)s.fromValue objCType]:"other",DMFadeBGFrom.objCType);
            return anim;
        }
        if(s.toValue&&(![s.toValue isKindOfClass:NSValue.class]||strcmp([(NSValue *)s.toValue objCType],DMFadeBGFrom.objCType)))return anim;
        CASpringAnimation *a=[s copy],*ref=DMFadeFGSpring;
        if(!a||a==s||object_getClass(a)!=object_getClass(s))return anim;
        a.fromValue=DMFadeBGFrom;
        // Match the visible group fading curve. Preserve the native endpoint,
        // native key and all other animation/lifecycle fields.
        a.mass=ref.mass;a.stiffness=ref.stiffness;a.damping=ref.damping;a.initialVelocity=ref.initialVelocity;
        a.timingFunction=ref.timingFunction;a.duration=ref.duration;a.beginTime=ref.beginTime;
        LPLog(@"fade-bg sync stable=%.4f orig=%.4f target=%.4f duration=%.3f",stable,from,to,a.duration);
        return a;
    }@catch(NSException *e){LPLog(@"fade-bg skipped exception");return anim;}
}
