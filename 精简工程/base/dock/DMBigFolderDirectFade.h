#pragma once
#include "DMFolderSideCloseRule.h"
// BigFolder8 — only the verified expanded ordinary Dock folder's actual
// zoom execution. Keep the native model, transition callback, spring
// lifetimes and view handoff. Cancel matched additive motion pairs on the
// real temporary foreground wrapper, then animate that same wrapper as a
// single group. No screenshot, fabricated panel or second visible copy.
__attribute__((visibility("hidden")))
@interface MSBDBFDirectRecord:NSObject
@property(nonatomic,strong) CALayer *layer;
@property(nonatomic,strong) CABasicAnimation *animation;
@property(nonatomic,copy) NSString *key;
@end
@implementation MSBDBFDirectRecord
@end
static BOOL BFDirectActive,BFDirectClosing;
static __weak id BFDirectAnimator,BFDirectFolder;
static __weak CALayer *BFDirectWrapper;
static NSMutableArray<MSBDBFDirectRecord*> *BFDirectRecords;
static unsigned BFDirectRun,BFGridTransforms,BFGridOpacity;
static BOOL BFGridReady,BFDirectRapid;
static __weak id BFRapidAnimator,BFRapidFolder;
static __weak CALayer *BFRapidWrapper;
static double BFRapidSX,BFRapidSY,BFRapidStartX,BFRapidStartY,BFRapidAlpha;
static CGPoint BFRapidPivot,BFRapidCenter,BFRapidAnchor,BFRapidStartP;
static BOOL BFDirectWrapperOK(CALayer *l);
__attribute__((visibility("hidden"))) extern BOOL DMBigFolderPinTile(UIView *icon);
static const void *BFDirectKeysKey=&BFDirectKeysKey;
// B13: bottom-axis A/B only. No presentation-tree inspection, no
// animationForKey probes, no retained diagnostic objects or delayed samples.
static __weak UIView *BF13Source;
static __weak id BF13Owner,BF13Folder;
static __weak CALayer *BF13Wrapper;
static unsigned BF13Run;
static BOOL BF13Closing;
// A verified tree and its visible pose are distinct. The prior segment is
// retained only for the identical native wrapper/parent/folder/side.
static __weak CALayer *BF14Parent;
static CGRect BF14Bounds;
static int BF14Side;
static double BF14SegmentAlpha,BF14SegmentTarget,BF14SegmentTime;
static BOOL BF14SegmentRapid;
static NSMapTable *BF14PreviousMap;
// Only native UUID -> our own (unique) animation key. No retained native
// animation, layer delegate, or stale view. Entries follow the live map.
static NSMutableDictionary<NSString*,NSString*> *BF15Pairs;
static unsigned BF15CellLogRun;

static double BF14Curve(double t,BOOL close){
 double lo=0,hi=1,x1=close?0:.42,x2=close?.58:1;
 for(unsigned i=0;i<24;i++){double u=(lo+hi)*.5,q=1-u,x=3*q*q*u*x1+3*q*u*u*x2+u*u*u;if(x<t)lo=u;else hi=u;}
 double u=(lo+hi)*.5;return u*u*(3-2*u);
}
static void BF14Remember(CALayer *w,double a,double target,BOOL rapid){
 BF14Parent=w.superlayer;BF14Bounds=w.bounds;BF14Side=gDockSideApplied;
 BF14SegmentAlpha=a;BF14SegmentTarget=target;BF14SegmentTime=CACurrentMediaTime();BF14SegmentRapid=rapid;
}


static void BFDirectRemoveKeys(NSMapTable *map){
 for(NSString *key in map.keyEnumerator.allObjects){
  CALayer *layer=[map objectForKey:key];
  [layer removeAnimationForKey:key];
 }
 [map removeAllObjects];
}
static void BF14ClearBottom(id animator){
 if(animator==BF13Owner){BF13Source=nil;BF13Owner=nil;BF13Folder=nil;BF13Wrapper=nil;BF13Run=0;BF13Closing=NO;}
}
static void BFDirectCleanup(id animator){
 BF14ClearBottom(animator);
 NSMapTable *map=objc_getAssociatedObject(animator,BFDirectKeysKey);
 if(map){BFDirectRemoveKeys(map);objc_setAssociatedObject(animator,BFDirectKeysKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
// Capture ownership before native cleanup; never inspect an animation or
// any delegate after native cleanup. A stale callback cannot erase new keys.
static id BF14CleanupCapture(id animator){
 NSMapTable *map=objc_getAssociatedObject(animator,BFDirectKeysKey);
 return map?@[map,@(BFDirectRun)]:nil;
}
static void BF14CleanupRetire(id animator,id ticket){
 if(!ticket)return;
 NSMapTable *map=ticket[0];unsigned run=[ticket[1] unsignedIntValue];
 NSMapTable *current=objc_getAssociatedObject(animator,BFDirectKeysKey);
 if(current!=map||run!=BFDirectRun){if(current!=map&&map!=BF14PreviousMap)BFDirectRemoveKeys(map);return;}
 if((BFDirectActive&&BFDirectAnimator==animator)||
    (BF14SegmentRapid&&BFRapidAnimator==animator&&BFRapidWrapper.superlayer&&CACurrentMediaTime()-BF14SegmentTime<.27)){
    BFLog([NSString stringWithFormat:@"RAPID14 cleanup deferred run=%u",run]);return;
 }
 BFDirectCleanup(animator);
}
static BOOL BFDirectBegin(id animator,double fraction,BOOL already){
 if(BFDirectActive||!BFInstalled||!BFConfigSeen||!NSThread.isMainThread||
    (fabs(fraction)>1e-5&&fabs(fraction-1)>1e-5))return NO;
 UIView *v=DFSource(animator);if(!v)v=DFGet(animator,"_referenceFolderIconView");
 if(![v isKindOfClass:objc_getClass("SBIconView")])v=DFGet(animator,"targetIconView");
 if(![v isKindOfClass:objc_getClass("SBIconView")]||!v.window||v.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(v))return NO;
 id folder=DFGet(DFGet(v,"icon"),"folder");
 if(!BFLaunchFolderEligible(folder))return NO;
 // Rapid reversals reuse the exact foreground wrapper confirmed by the
 // previous full-size transition. Sample BEFORE removing our old keys.
 CALayer *prior=BFRapidWrapper;
 // Do not query a cached presentation unless the model tree is still attached.
 BOOL tree=already&&prior&&prior.superlayer==BF14Parent&&BF14Parent&&
    gDockSideApplied==BF14Side&&CGRectEqualToRect(prior.bounds,BF14Bounds)&&
    animator==BFRapidAnimator&&folder==BFRapidFolder&&folder==BFGeometryFolder&&
    BFDirectWrapperOK(prior)&&BFRapidSX>2&&BFRapidSY>2&&
    hypot(prior.anchorPoint.x-BFRapidAnchor.x,prior.anchorPoint.y-BFRapidAnchor.y)<.001;
 CALayer *live=tree?prior.presentationLayer:nil;
 BFDirectRapid=tree;
 if(tree){
   double elapsed=fmax(0,CACurrentMediaTime()-BF14SegmentTime);
   double t=fmin(1,elapsed/.25),u=BF14Curve(t,BF14SegmentTarget==0);
   double expected=BF14SegmentAlpha+(BF14SegmentTarget-BF14SegmentAlpha)*u;
   // Alpha is the same phase as the centered scale. A missing first frame
   // remains at the previous visible starting endpoint; no forced full flash.
   double a=live&&isfinite(live.opacity)&&live.opacity>=0&&live.opacity<=1?live.opacity:(elapsed<.017?BF14SegmentAlpha:expected);
   double z=1.05-.05*a;
   CATransform3D matrix=live?live.transform:CATransform3DIdentity;
   double x=matrix.m11/BFRapidSX,y=matrix.m22/BFRapidSY;
   CGPoint p=CGPointMake(BFRapidCenter.x+(BFRapidPivot.x-BFRapidCenter.x)*z,
                         BFRapidCenter.y+(BFRapidPivot.y-BFRapidCenter.y)*z);
   BOOL pose=live&&isfinite(x)&&isfinite(y)&&fabs(x-z)<.008&&fabs(y-z)<.008&&
       hypot(live.position.x-p.x,live.position.y-p.y)<2.;
   BFRapidAlpha=a;BFRapidStartX=pose?matrix.m11:BFRapidSX*z;BFRapidStartY=pose?matrix.m22:BFRapidSY*z;
   BFRapidStartP=pose?live.position:p;
   BFLog([NSString stringWithFormat:@"RAPID14 tree=1 pose=%d ratio=%.5f,%.5f intended=%.5f alpha=%.5f expected=%.5f",pose,x,y,z,a,expected]);
 }else if(already)BFLog(@"RAPID14 tree=0; native fallback");
 // Keep the previous correction alive until native adds are finished.
 // Detach its map so the new generation cannot be cleaned by its timer.
 if(BFDirectRapid){
  BF14PreviousMap=objc_getAssociatedObject(animator,BFDirectKeysKey);
  objc_setAssociatedObject(animator,BFDirectKeysKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  BF14ClearBottom(animator);
 }else {BF15Pairs=nil;BFDirectCleanup(animator);}
 BFDirectActive=YES;BFDirectClosing=fraction<.5;BFDirectAnimator=animator;BFDirectFolder=folder;
 BFDirectWrapper=BFDirectRapid?prior:nil;BFDirectRecords=[NSMutableArray array];++BFDirectRun;
 if(!gDockSideApplied&&BFDirectClosing){BF13Source=v;BF13Owner=animator;BF13Folder=folder;BF13Wrapper=BFDirectWrapper;BF13Run=BFDirectRun;BF13Closing=YES;}
 BFGridTransforms=BFGridOpacity=0;BFGridReady=BFDirectRapid;
 // The tile pin is behavior, not diagnostic. Execute even in a silent build.
 if(BFDirectClosing){
  BOOL pinned=DMBigFolderPinTile(v);
  BFLog([NSString stringWithFormat:@"SLOT-PIN run=%u applied=%d",BFDirectRun,pinned]);
 }
 BFLog([NSString stringWithFormat:@"DIRECT-BEGIN run=%u side=%d close=%d already=%d rapid=%d",BFDirectRun,gDockSideApplied,BFDirectClosing,already,BFDirectRapid]);
 return YES;
}
static BOOL BFDirectDescendant(CALayer *l,CALayer *parent){
 for(unsigned n=0;l&&n<25;n++,l=l.superlayer)if(l==parent)return YES;
 return NO;
}
static BOOL BFDirectPanelNode(CALayer *l,unsigned depth,unsigned *budget){
 if(!l||depth>12||!*budget)return NO;--*budget;
 if(object_getClass(l.delegate)==objc_getClass("SBFloatyFolderBackgroundClipView"))return YES;
 for(CALayer *child in l.sublayers)if(BFDirectPanelNode(child,depth+1,budget))return YES;
 return NO;
}
// Fix1: recognize the exact expanded geometry that SpringBoard moved from
// our side Dock's upright parent into its own screen-upright folder
// container when launching an app window. Never re-run the rotated Dock
// pivot correction on this already-correct native container.
static __weak CALayer *BFSideCloseWrapper,*BFSideCloseParent;
static unsigned BFSideCloseRun;
static BOOL BFSideCloseNative(CALayer *l){
 if(!BFDirectClosing||!BFDirectFolder||BFDirectFolder!=BFRapidFolder||
    BFDirectFolder!=BFGeometryFolder||gDockSideApplied!=BF14Side)return NO;
 CALayer *p=l.superlayer;
 if(!p)return NO;
 if(BFSideCloseRun==BFDirectRun&&BFSideCloseWrapper==l&&BFSideCloseParent==p)return YES;
 // All delegate access is synchronous from the live addition transaction.
 Class cls=objc_getClass("SBFolderContainerView");
 id d=p.delegate;
 BOOL native=cls&&object_getClass(d)==cls&&[d isKindOfClass:UIView.class]&&((UIView*)d).layer==p;
 UIView *v=native?(UIView*)d:nil;
 id<UICoordinateSpace> screen=UIScreen.mainScreen.coordinateSpace;
 CGPoint o=CGPointMake(NAN,NAN),x=o,y=o;
 BOOL main=v.window&&v.window.screen==UIScreen.mainScreen;
 if(main){o=[v convertPoint:CGPointZero toCoordinateSpace:screen];x=[v convertPoint:CGPointMake(1,0) toCoordinateSpace:screen];y=[v convertPoint:CGPointMake(0,1) toCoordinateSpace:screen];}
 BOOL basis=main&&hypot(o.x,o.y)<1&&hypot(x.x-o.x-1,x.y-o.y)<.05&&hypot(y.x-o.x,y.y-o.y-1)<.05;
 unsigned budget=500;BOOL clip=native&&basis&&BFDirectPanelNode(l,0,&budget);
 CGPoint c=CGPointMake(CGRectGetMidX(BFGeometryPanel),CGRectGetMidY(BFGeometryPanel));
 BFSCFacts facts={.side=gDockSideApplied,.lastSide=BF14Side,.closing=BFDirectClosing,.sameFolder=BFDirectFolder==BFRapidFolder&&BFDirectFolder==BFGeometryFolder,
    .priorOpen=BF14SegmentTarget==1,.sameBounds=CGRectEqualToRect(l.bounds,BF14Bounds),.nativeContainer=native,.screenBasis=basis,.hasClip=clip,
    .identitySublayers=CATransform3DIsIdentity(l.sublayerTransform),.x=l.position.x,.y=l.position.y,.ax=l.anchorPoint.x,.ay=l.anchorPoint.y,
    .oldX=BFRapidPivot.x,.oldY=BFRapidPivot.y,.oldAX=BFRapidAnchor.x,.oldAY=BFRapidAnchor.y,.cx=c.x,.cy=c.y,.oldCX=BFRapidCenter.x,.oldCY=BFRapidCenter.y};
 BOOL ok=BFSCNativeClose(facts);
 // Emit once per attempted wrapper; valid wrapper is subsequently cached
 // for this transaction only. No retained view or extra animation.
 static unsigned lastLog;
 if(lastLog!=BFDirectRun){lastLog=BFDirectRun;
  BFLog([NSString stringWithFormat:@"SIDE-CLOSE run=%u applied=%d parent=%@ basis=%d origin=%@ clip=%d priorOpen=%d sameBounds=%d pivotDelta=%.6f anchorDelta=%.6f centerDelta=%.6f",BFDirectRun,ok,NSStringFromClass([d class]),basis,NSStringFromCGPoint(o),clip,facts.priorOpen,facts.sameBounds,hypot(facts.x-facts.oldX,facts.y-facts.oldY),hypot(facts.ax-facts.oldAX,facts.ay-facts.oldAY),hypot(facts.cx-facts.oldCX,facts.cy-facts.oldCY)]);
 }
 if(ok){BFSideCloseRun=BFDirectRun;BFSideCloseWrapper=l;BFSideCloseParent=p;}
 return ok;
}
static BOOL BFDirectWrapperOK(CALayer *l){
 if(!l||object_getClass(l.delegate)!=objc_getClass("SBFTouchPassThroughView")||
    !l.superlayer||!CATransform3DIsIdentity(l.superlayer.transform))return NO;
 CGSize r=UIScreen.mainScreen.coordinateSpace.bounds.size,b=l.bounds.size;
 if(fabs(b.width-r.width)>1||fabs(b.height-r.height)>1)return NO;
 if(hypot(l.anchorPoint.x-.5,l.anchorPoint.y-.5)<.12)return NO;
 if(gDockSideApplied){
  // Exact BF6 wrapper marker has already been installed this transaction.
  return objc_getAssociatedObject(l,DFWrapperKey)!=nil||BFSideCloseNative(l);
 }
 unsigned budget=500;return BFDirectPanelNode(l,0,&budget);
}
static BOOL BFDirectGeometryKey(NSString *kp){
 return [kp hasPrefix:@"transform.scale"]||[kp isEqual:@"position"]||[kp hasPrefix:@"position."]||
        [kp isEqual:@"bounds"]||[kp hasPrefix:@"bounds."]||[kp isEqual:@"opacity"];
}
static void BFDirectObserve(CALayer *l,CAAnimation *a,NSString *key){
 if(!BFDirectActive||!l||BFDirectRecords.count>=480||![a isKindOfClass:CABasicAnimation.class])return;
 @try{
  CABasicAnimation *b=(CABasicAnimation*)a;
  if(!b.additive||!BFDirectGeometryKey(b.keyPath)||!b.fromValue||!b.toValue||!key)return;
  if([b.keyPath hasPrefix:@"transform.scale"]&&fabs(b.duration-.001)<.0001&&[b.fromValue isKindOfClass:NSNumber.class]&&fabs([b.fromValue doubleValue])>1.&&BFDirectWrapperOK(l)){
    if(!BFDirectWrapper){BFDirectWrapper=l;if(BF13Run==BFDirectRun&&BF13Closing)BF13Wrapper=l;}
  }
  MSBDBFDirectRecord *r=[MSBDBFDirectRecord new];r.layer=l;r.animation=[b copy];r.key=key;
  if(r.animation)[BFDirectRecords addObject:r];
 }@catch(NSException *e){}
}
// Only additive scalar, point, size and rect values are accepted, and
// only opposite native pairs. CATransform3D is not a numeric vector.
static NSUInteger BFDirectNumbers(id value,double out[4],int *type){
 if([value isKindOfClass:NSNumber.class]){*type=1;out[0]=[value doubleValue];return isfinite(out[0])?1:0;}
 if(![value isKindOfClass:NSValue.class])return 0;
 const char* t=[(NSValue*)value objCType];
 if(!strcmp(t,@encode(CGPoint))){CGPoint p=[value CGPointValue];*type=2;out[0]=p.x;out[1]=p.y;}
 else if(!strcmp(t,@encode(CGSize))){CGSize p=[value CGSizeValue];*type=3;out[0]=p.width;out[1]=p.height;}
 else if(!strcmp(t,@encode(CGRect))){CGRect p=[value CGRectValue];*type=4;out[0]=p.origin.x;out[1]=p.origin.y;out[2]=p.size.width;out[3]=p.size.height;}
 else return 0;
 NSUInteger n=*type==4?4:2;for(NSUInteger i=0;i<n;i++)if(!isfinite(out[i])||fabs(out[i])>100000)return 0;
 return n;
}
static id BFDirectInvert(id v){
 double a[4]={};int type=0;if(!BFDirectNumbers(v,a,&type))return nil;
 if(type==1)return @(-a[0]);
 if(type==2)return [NSValue valueWithCGPoint:CGPointMake(-a[0],-a[1])];
 if(type==3)return [NSValue valueWithCGSize:CGSizeMake(-a[0],-a[1])];
 return [NSValue valueWithCGRect:CGRectMake(-a[0],-a[1],-a[2],-a[3])];
}
static BOOL BFDirectValueMatch(id a,id b,double sign){
 double x[4]={},y[4]={};int t=0,u=0;NSUInteger n=BFDirectNumbers(a,x,&t),m=BFDirectNumbers(b,y,&u);
 if(!n||n!=m||t!=u)return NO;
 for(NSUInteger i=0;i<n;i++)if(fabs(x[i]-sign*y[i])>.0001)return NO;
 return YES;
}
static BOOL BFDirectZero(id a){
 double x[4]={};int t=0;NSUInteger n=BFDirectNumbers(a,x,&t);if(!n)return NO;
 for(NSUInteger i=0;i<n;i++)if(fabs(x[i])>.0001)return NO;
 return YES;
}
static CABasicAnimation *BFDirectCounter(MSBDBFDirectRecord *r){
 CABasicAnimation *s=r.animation,*copy=[s copy];id f=BFDirectInvert(s.fromValue),t=BFDirectInvert(s.toValue);
 if(!copy||copy==s||!f||!t)return nil;
 copy.delegate=nil;copy.fromValue=f;copy.toValue=t;
 if(s.byValue){id b=BFDirectInvert(s.byValue);if(!b)return nil;copy.byValue=b;}
 return copy;
}
static void BFDirectAdd(CALayer *l,CAAnimation*a,NSString *suffix){
 if(!l||!a||!LPMatchAdd0)return;
 NSString *key=[NSString stringWithFormat:@"msbd.bigfolder.direct.%u.%@",BFDirectRun,suffix];
 LPMatchAdd0(l,sel_registerName("addAnimation:forKey:"),a,key);
 id animator=BFDirectAnimator;
 if(animator){
  NSMapTable *map=objc_getAssociatedObject(animator,BFDirectKeysKey);
  if(!map){map=[NSMapTable strongToWeakObjectsMapTable];objc_setAssociatedObject(animator,BFDirectKeysKey,map,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
  [map setObject:l forKey:key];
 }
}
static void BFDirectGroup(CALayer *l,NSString *kp,id from,id to,BOOL additive){
 CABasicAnimation *a=[CABasicAnimation animationWithKeyPath:kp];a.fromValue=from;a.toValue=to;a.additive=additive;
 a.duration=.25;a.timingFunction=[CAMediaTimingFunction functionWithName:BFDirectClosing?kCAMediaTimingFunctionEaseOut:kCAMediaTimingFunctionEaseIn];
 a.fillMode=kCAFillModeBoth;a.removedOnCompletion=NO;BFDirectAdd(l,a,kp);
}
// BigFolder10: native BF9 trace shows forty SBIconView transform springs
// and one actual-image / tiny-image crossfade per cell. Change the native
// animation before it is added, keeping the original key and delegate.
static BOOL BFGridOuterReady(void){
 CALayer *w=BFDirectWrapper;
 if(!w||BFDirectFolder!=BFGeometryFolder||!BFDirectWrapperOK(w)||(!BFDirectRapid&&fabs(w.opacity-1)>.01))return NO;
 if(BFGridReady)return YES;
 double sx=0,sy=0;CGRect rect=BFGeometryPanel;
 for(MSBDBFDirectRecord *r in BFDirectRecords){
  CABasicAnimation *a=r.animation;
  if(r.layer!=w||object_getClass(a)!=CABasicAnimation.class||fabs(a.duration-.001)>.0001||
     ![a.fromValue isKindOfClass:NSNumber.class]||!BFDirectValueMatch(a.fromValue,a.toValue,1))continue;
  for(MSBDBFDirectRecord *q in BFDirectRecords){
   CABasicAnimation *b=q.animation;
   if(q.layer!=w||![b isKindOfClass:CASpringAnimation.class]||![b.keyPath isEqual:a.keyPath]||
      b.duration<.1||b.duration>1.||!BFDirectZero(b.fromValue)||!BFDirectValueMatch(a.toValue,b.toValue,-1))continue;
   if([a.keyPath isEqual:@"transform.scale.x"])sx=1+fabs([a.fromValue doubleValue]);
   if([a.keyPath isEqual:@"transform.scale.y"])sy=1+fabs([a.fromValue doubleValue]);
  }
 }
 BFGridReady=sx>=2&&sy>=2&&sx<=50&&sy<=50&&rect.size.width>=500&&fabs(sy-sx*rect.size.height/rect.size.width)<=.05;
 if(BFSideCloseRun==BFDirectRun&&BFSideCloseWrapper==w)BFGridReady=BFGridReady&&BFSCScaleMatch(sx,sy,BFRapidSX,BFRapidSY);
 return BFGridReady;
}
static CALayer *BFGridAncestor(CALayer *l,const char *name,CALayer *stop){
 Class c=objc_getClass(name);if(!c)return nil;
 for(unsigned i=0;l&&l!=stop&&i<20;i++,l=l.superlayer)if([l.delegate isKindOfClass:c])return l;
 return nil;
}
static BOOL BFGridIdentity(CATransform3D t){
 const CGFloat *a=(const CGFloat*)&t,*b=(const CGFloat*)&CATransform3DIdentity;
 for(unsigned i=0;i<16;i++)if(!isfinite(a[i])||fabs(a[i]-b[i])>.025)return NO;
 return YES;
}
static BOOL BFGridReadTransform(id v,CATransform3D *out){
 if(![v isKindOfClass:NSValue.class]||[v isKindOfClass:NSNumber.class])return NO;
 const char *type=[v objCType];NSUInteger size=0;
 if(!type||!NSGetSizeAndAlignment(type,&size,NULL)||size!=sizeof(CATransform3D))return NO;
 [v getValue:out size:sizeof(CATransform3D)];
 const CGFloat *a=(const CGFloat*)out;for(unsigned i=0;i<16;i++)if(!isfinite(a[i]))return NO;
 return YES;
}
static CAAnimation *BFGridMotion(CALayer *l,CAAnimation *anim,NSString *key){
 if(!BFDirectActive||!BFDirectWrapper||!BFDirectDescendant(l,BFDirectWrapper)||
    ![anim isKindOfClass:CABasicAnimation.class]||!BFGridOuterReady())return anim;
 @try{
  CABasicAnimation *a=(CABasicAnimation*)anim;CALayer *root=BFDirectWrapper;
  CALayer *list=BFGridAncestor(l,"SBIconListView",root),*clip=BFGridAncestor(l,"SBFloatyFolderBackgroundClipView",root);
  if(!clip){
   // Native tiny folder backdrop, distinct from actual expanded panel.
   if(object_getClass(l.delegate)==objc_getClass("MTMaterialView")&&
      object_getClass(l.superlayer.delegate)==objc_getClass("SBFolderIconImageView")&&
      [a.keyPath isEqual:@"opacity"]&&!a.additive&&[a.fromValue isKindOfClass:NSNumber.class]&&
      !a.toValue&&!a.byValue&&fabs(BFDirectClosing?[a.fromValue doubleValue]:l.opacity)<.01){
     CABasicAnimation *copy=[a copy];if(copy&&copy!=a){copy.fromValue=@0;copy.toValue=@0;++BFGridOpacity;return copy;}
   }
   return anim;
  }
  if(object_getClass(l.delegate)==objc_getClass("MTMaterialView")&&
     object_getClass(l.superlayer.delegate)==objc_getClass("SBFolderBackgroundView")&&
     [a.keyPath isEqual:@"cornerRadius"]&&a.additive&&
     [a.fromValue isKindOfClass:NSNumber.class]&&[a.toValue isKindOfClass:NSNumber.class]&&
     fabs([a.toValue doubleValue])<.001&&!a.byValue){
   CABasicAnimation *copy=[a copy];if(copy&&copy!=a){
    id fixed=BFDirectClosing?a.fromValue:a.toValue;copy.fromValue=fixed;copy.toValue=fixed;return copy;
   }
  }
  CALayer *icon=BFGridAncestor(l,"SBIconView",list?:clip);
  BOOL cellTransform=list&&icon==l&&l.superlayer==list&&[a.keyPath isEqual:@"transform"];
  if(BFDirectRapid&&cellTransform){
   // BF14 incorrectly required the literal native key "transform".
   // UIKit generates a fresh suffixed key on many reversals. The actual
   // real-cell list ancestry + keyPath is the scope, not the key spelling.
   BOOL eligible=key.length&&!a.byValue&&isfinite(a.duration)&&a.duration>.05&&a.duration<1.&&
      ([a isKindOfClass:CASpringAnimation.class]||object_getClass(a)==CABasicAnimation.class);
   if(BF15CellLogRun!=BFDirectRun){
    BF15CellLogRun=BFDirectRun;
    CATransform3D m=l.transform;
    BFLog([NSString stringWithFormat:@"RAPID15 cell run=%u key=%@ kp=%@ add=%d dur=%.4f eligible=%d model=%.5f,%.5f,%.3f,%.3f",
      BFDirectRun,key,a.keyPath,a.additive,a.duration,eligible,m.m11,m.m22,m.m41,m.m42]);
   }
   if(!eligible)return anim;
   CABasicAnimation *copy=[a copy];if(!copy||copy==a)return anim;
   id fixed=[NSValue valueWithCATransform3D:CATransform3DIdentity];
   copy.additive=NO;copy.fromValue=fixed;copy.toValue=fixed;++BFGridTransforms;return copy;
  }
  if(cellTransform&&a.additive&&[a isKindOfClass:CASpringAnimation.class]&&fabs(a.duration-.5)<.02&&!a.byValue){
   CATransform3D from,to;
   if(!BFGridReadTransform(a.fromValue,&from)||!BFGridReadTransform(a.toValue,&to)||!BFGridIdentity(to)){
    static unsigned misses;if(misses++<4)BFLog([NSString stringWithFormat:@"GRID-SKIP transform values fromType=%s toType=%s",[a.fromValue isKindOfClass:NSValue.class]?[a.fromValue objCType]:"?",[a.toValue isKindOfClass:NSValue.class]?[a.toValue objCType]:"?"]);return anim;
   }
   // In the open direction native model is already identity; on close,
   // the starting additive matrix exactly cancels the compact model.
   if((!BFDirectClosing&&!BFGridIdentity(l.transform))||
      (BFDirectClosing&&!BFGridIdentity(CATransform3DConcat(l.transform,from)))){
    static unsigned misses;if(misses++<4)BFLog([NSString stringWithFormat:@"GRID-SKIP inverse close=%d model %.5f %.5f %.5f from %.5f %.5f %.5f",BFDirectClosing,l.transform.m11,l.transform.m41,l.transform.m42,from.m11,from.m41,from.m42]);return anim;
   }
   CABasicAnimation *copy=[a copy];if(!copy||copy==a)return anim;
   id fixed=BFDirectClosing?a.fromValue:a.toValue;
   copy.fromValue=fixed;copy.toValue=fixed;
   ++BFGridTransforms;return copy;
  }
  if(![a.keyPath isEqual:@"opacity"]||a.additive||![a.fromValue isKindOfClass:NSNumber.class]||a.toValue||a.byValue)return anim;
  double target=-1;
  if(object_getClass(l.delegate)==objc_getClass("SBFolderBackgroundView")&&l.superlayer==clip){
   BF15GlassView((UIView*)l.delegate,BFGeometryPanel.size,YES);
   target=1; // unchanged animation bookkeeping; hidden decorative layer does not draw
  }
  if(list&&l==list){
   // Offscreen other pages must stay native, including their alpha.
   return anim;
  }
  if(list&&icon&&icon.superlayer==list){
   BOOL cross=BFGridAncestor(l,"SBIconImageCrossfadeView",icon)!=nil;
   if(cross&&[l.delegate isKindOfClass:objc_getClass("SBIconImageView")])target=1;
   else if(cross&&object_getClass(l.delegate)==UIImageView.class&&l.bounds.size.width<32&&l.bounds.size.height<32)target=0;
   else if(BFGridAncestor(l,"SBIconLegibilityLabelView",icon))target=1;
  }
  if(target<0)return anim;
  double nativeEndpoint=BFDirectClosing?[a.fromValue doubleValue]:l.opacity;
  if(!BFDirectRapid&&fabs(nativeEndpoint-target)>.01)return anim;
  CABasicAnimation *copy=[a copy];if(!copy||copy==a)return anim;
  copy.fromValue=@(target);copy.toValue=@(target);++BFGridOpacity;return copy;
 }@catch(NSException *e){return anim;}
}
// Cancel each active native scalar on the exact verified wrapper once.
// Native keys are generated as keyPath-UUID; never touch another layer or
// an unidentified animation name. Copies have the same timing; the native
// keys/delegates themselves are not removed/re-added.
static NSArray<NSArray*> *BF15RapidCounters(CALayer *w,NSMutableDictionary *next,NSMutableArray *transfers){
 NSMutableArray *plan=[NSMutableArray array];
 NSArray<NSString*> *keys=w.animationKeys;
 NSSet *present=[NSSet setWithArray:keys?:@[]];
 for(NSString *key in keys){
  if(!([key hasPrefix:@"transform.scale.x-"]||[key hasPrefix:@"transform.scale.y-"]||
       [key hasPrefix:@"transform.scale.xy-"]||[key hasPrefix:@"position-"]||
       [key hasPrefix:@"position.x-"]||[key hasPrefix:@"position.y-"]))continue;
  // B14 logs proved the native UUID persists across all rapid generations.
  // Keep exactly its already-running inverse, matched on this layer and
  // owned by the retiring map; don't restart it or make duplicates.
  NSString *old=BF15Pairs[key];
  if(old&&[present containsObject:old]&&[BF14PreviousMap objectForKey:old]==w){
   next[key]=old;[transfers addObject:old];continue;
  }
  CAAnimation *raw=[w animationForKey:key];
  if(![raw isKindOfClass:CABasicAnimation.class])continue;
  CABasicAnimation *a=(CABasicAnimation*)raw;NSString *kp=a.keyPath;
  if(!([kp isEqualToString:@"transform.scale.x"]||[kp isEqualToString:@"transform.scale.y"]||[kp isEqualToString:@"transform.scale.xy"]||
       [kp isEqualToString:@"position"]||[kp isEqualToString:@"position.x"]||[kp isEqualToString:@"position.y"]))continue;
  if(!a.additive)continue;
  NSString *prefix=[kp stringByAppendingString:@"-"];
  if(![key hasPrefix:prefix]||![[NSUUID alloc] initWithUUIDString:[key substringFromIndex:prefix.length]])continue;
  if(!a.fromValue||!a.toValue||!isfinite(a.duration)||a.duration<=0||a.duration>1||a.byValue)continue;
  if(!BFDirectInvert(a.fromValue)||!BFDirectInvert(a.toValue))continue;
  MSBDBFDirectRecord *r=[MSBDBFDirectRecord new];r.animation=a;
  CABasicAnimation *counter=BFDirectCounter(r);if(!counter)continue;
  [plan addObject:@[key,counter]];
 }
 return plan;
}
static BOOL BFRapidFinish(CALayer *w){
 if(!BFDirectRapid||w!=BFRapidWrapper||!BFDirectWrapperOK(w)||
    hypot(w.anchorPoint.x-BFRapidAnchor.x,w.anchorPoint.y-BFRapidAnchor.y)>.001)return NO;
 double z=BFDirectClosing?1.05:1,alpha=BFDirectClosing?0:1;
 CGPoint p=CGPointMake(BFRapidCenter.x+(BFRapidPivot.x-BFRapidCenter.x)*z,
                        BFRapidCenter.y+(BFRapidPivot.y-BFRapidCenter.y)*z);
 NSMutableDictionary *next=[NSMutableDictionary dictionary];NSMutableArray *transfers=[NSMutableArray array];
 NSArray<NSArray*> *plan=BF15RapidCounters(w,next,transfers);
 [CATransaction begin];[CATransaction setDisableActions:YES];
 // Transfer ownership BEFORE retiring the old map; any old 1200ms timer
 // loses access to adopted keys. Native keys that disappeared, and only
 // old group keys, are discarded by this retirement.
 NSMapTable *newMap=[NSMapTable strongToWeakObjectsMapTable];
 objc_setAssociatedObject(BFDirectAnimator,BFDirectKeysKey,newMap,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 for(NSString *own in transfers){[BF14PreviousMap removeObjectForKey:own];[newMap setObject:w forKey:own];}
 BFDirectRemoveKeys(BF14PreviousMap);BF14PreviousMap=nil;
 NSUInteger n=0;
 for(NSArray *item in plan){NSString *suffix=[NSString stringWithFormat:@"rapid.cancel.%lu",(unsigned long)n++];
  NSString *own=[NSString stringWithFormat:@"msbd.bigfolder.direct.%u.%@",BFDirectRun,suffix];
  BFDirectAdd(w,item[1],suffix);next[item[0]]=own;
 }
 BF15Pairs=next;
 BFDirectGroup(w,@"transform.scale.x",@(BFRapidStartX),@(BFRapidSX*z),NO);
 BFDirectGroup(w,@"transform.scale.y",@(BFRapidStartY),@(BFRapidSY*z),NO);
 BFDirectGroup(w,@"position",[NSValue valueWithCGPoint:BFRapidStartP],[NSValue valueWithCGPoint:p],NO);
 BFDirectGroup(w,@"opacity",@(BFRapidAlpha),@(alpha),NO);
 [CATransaction commit];
 BF14Remember(w,BFRapidAlpha,alpha,YES);
 BFLog([NSString stringWithFormat:@"RAPID15 pairs=%lu new=%lu reused=%lu model=%.5f,%.5f",(unsigned long)next.count,(unsigned long)n,(unsigned long)transfers.count,w.transform.m11,w.transform.m22]);
 NSMapTable *map=objc_getAssociatedObject(BFDirectAnimator,BFDirectKeysKey);
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{BFDirectRemoveKeys(map);});
 BFLog([NSString stringWithFormat:@"RAPID-FADE run=%u close=%d start=%.5f,%.5f alpha=%.3f target=%.3f",BFDirectRun,BFDirectClosing,BFRapidStartX/BFRapidSX,BFRapidStartY/BFRapidSY,BFRapidAlpha,alpha]);
 return YES;
}
static void BFDirectEnd(id animator,BOOL scope){
 if(!scope||!BFDirectActive||animator!=BFDirectAnimator)return;
 BFDirectActive=NO;
 BFLog([NSString stringWithFormat:@"GRID-MOTION run=%u close=%d transforms=%u opacity=%u",BFDirectRun,BFDirectClosing,BFGridTransforms,BFGridOpacity]);
 @try{
  CALayer *w=BFDirectWrapper;NSArray<MSBDBFDirectRecord*> *records=BFDirectRecords;
  if(BFDirectRapid&&BFRapidFinish(w))return;
  if(!w||BFDirectFolder!=BFGeometryFolder||!BFDirectWrapperOK(w)||fabs(w.opacity-1)>.01){
   BFLog([NSString stringWithFormat:@"DIRECT-FALLBACK run=%u wrapper=%d records=%lu geometry=%d",BFDirectRun,w!=nil,(unsigned long)records.count,BFDirectFolder==BFGeometryFolder]);return;
  }
  // No animation is touched until both exact native wrapper scale pairs
  // have been identified. Match each short constant with its opposite
  // native spring; originals are left running for native completions.
  NSMutableArray<NSArray<MSBDBFDirectRecord*>*> *pairs=[NSMutableArray array];
  NSMutableSet *used=[NSMutableSet set];
  double sx=0,sy=0;
  for(NSUInteger i=0;i<records.count;i++){
   MSBDBFDirectRecord *r=records[i];CABasicAnimation *a=r.animation;
   if(!BFDirectDescendant(r.layer,w)||object_getClass(a)!=CABasicAnimation.class||fabs(a.duration-.001)>.0001||
      !BFDirectValueMatch(a.fromValue,a.toValue,1)||BFDirectZero(a.fromValue))continue;
   for(NSUInteger j=i+1;j<records.count;j++){
    MSBDBFDirectRecord *q=records[j];CABasicAnimation *b=q.animation;
    if(q.layer!=r.layer||![b.keyPath isEqual:a.keyPath]||![b isKindOfClass:CASpringAnimation.class]||
       b.duration<.1||b.duration>1.||[used containsObject:q]||!BFDirectZero(b.fromValue)||!BFDirectValueMatch(a.toValue,b.toValue,-1))continue;
    if(r.layer==w&&[a.fromValue isKindOfClass:NSNumber.class]){
     double scale=1+fabs([a.fromValue doubleValue]);
     if([a.keyPath isEqual:@"transform.scale.x"])sx=scale;
     else if([a.keyPath isEqual:@"transform.scale.y"])sy=scale;
     else if([a.keyPath isEqual:@"transform.scale.xy"])sx=sy=scale;
    }
    [pairs addObject:@[r,q]];[used addObject:q];break;
   }
  }
  CGRect rect=BFGeometryPanel;
  if(sx<2||sy<2||sx>50||sy>50||rect.size.width<500||fabs(sy-sx*rect.size.height/rect.size.width)>.05||
     (BFSideCloseRun==BFDirectRun&&BFSideCloseWrapper==w&&!BFSCScaleMatch(sx,sy,BFRapidSX,BFRapidSY))){
    BFLog([NSString stringWithFormat:@"DIRECT-FALLBACK run=%u pair count=%lu sx=%.6f sy=%.6f",BFDirectRun,(unsigned long)pairs.count,sx,sy]);return;
  }
  // First create all inverse clones. The original animations remain in
  // place with their native delegates and lifecycle. Counter springs are
  // additive with identical timing, so visible translation/scale cancels.
  NSMutableArray *plan=[NSMutableArray array];
  for(NSArray *pair in pairs){
   if(!BFDirectClosing){MSBDBFDirectRecord *r=pair[0];CABasicAnimation *a=BFDirectCounter(r);if(!a)return;[plan addObject:@[r.layer,a]];}
   MSBDBFDirectRecord *r=pair[1];CABasicAnimation *a=BFDirectCounter(r);if(!a)return;[plan addObject:@[r.layer,a]];
  }
  NSUInteger count=0;
  [CATransaction begin];[CATransaction setDisableActions:YES];
  for(NSArray *item in plan)BFDirectAdd(item[0],item[1],[NSString stringWithFormat:@"cancel.%lu",(unsigned long)count++]);
  // All scales are now held at their expanded endpoints. Apply the same
  // 105% central scale as Launchpad. The extra translation compensates the
  // native wrapper's off-center Dock pivot, so the actual panel center
  // stays fixed. All four effects share the same .25s timing.
  CGPoint c=CGPointMake(CGRectGetMidX(rect),CGRectGetMidY(rect)),p=w.position;
  BFRapidAnimator=animator;BFRapidFolder=BFDirectFolder;BFRapidWrapper=w;BFRapidSX=sx;BFRapidSY=sy;BFRapidPivot=p;BFRapidCenter=c;BFRapidAnchor=w.anchorPoint;
  BF14Remember(w,BFDirectClosing?1:0,BFDirectClosing?0:1,NO);
  double start=BFDirectClosing?0:.05,end=BFDirectClosing?.05:0;
  BFDirectGroup(w,@"transform.scale.x",@(start*sx),@(end*sx),YES);
  BFDirectGroup(w,@"transform.scale.y",@(start*sy),@(end*sy),YES);
  BFDirectGroup(w,@"position",[NSValue valueWithCGPoint:CGPointMake(start*(p.x-c.x),start*(p.y-c.y))],
      [NSValue valueWithCGPoint:CGPointMake(end*(p.x-c.x),end*(p.y-c.y))],YES);
  BFDirectGroup(w,@"opacity",@(BFDirectClosing?1:0),@(BFDirectClosing?0:1),NO);
  [CATransaction commit];
  // Native cleanup removes the counter keys synchronously, including
  // icons reparented into the live folder. Bounded safety net for paths
  // where the native animator disappears without that callback.
  NSMapTable *map=objc_getAssociatedObject(animator,BFDirectKeysKey);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{BFDirectRemoveKeys(map);});
  BFLog([NSString stringWithFormat:@"DIRECT-FADE run=%u side=%d close=%d pairs=%lu cancel=%lu sx=%.6f sy=%.6f center=%@ pivot=%@",BFDirectRun,gDockSideApplied,BFDirectClosing,(unsigned long)pairs.count,(unsigned long)count,sx,sy,NSStringFromCGPoint(c),NSStringFromCGPoint(p)]);
 }@catch(NSException *e){BFLog(@"DIRECT exception; native lifecycle retained");}
 @finally{BFDirectRemoveKeys(BF14PreviousMap);BF14PreviousMap=nil;BFDirectRecords=nil;BFDirectAnimator=nil;BFDirectWrapper=nil;BFDirectFolder=nil;BFDirectRapid=NO;}
}

// Existing native class/selector contract from the verified side fix;
// copy the incoming live object, preserve all other flags and lifecycle.
// Never inspect stored animations or layer delegates during cleanup.
static CAAnimation *BF13BottomMatch(CALayer *l,CAAnimation *a,NSString *key){
 if(!NSThread.isMainThread||gDockSideApplied!=0||!BF13Closing||BF13Run!=BFDirectRun||
    ![key isEqualToString:@"SBDockIconZoomDownMatchMoveKey"]||
    !LPMatchClass||object_getClass(a)!=LPMatchClass)return a;
 @try{
  UIView *source=BF13Source;
  id owner=BF13Owner,folder=BF13Folder;
  BOOL active=BFDirectActive&&BFDirectAnimator==owner&&BFDirectFolder==folder&&l==BFDirectWrapper;
  BOOL late=!BFDirectActive&&l==BF13Wrapper;
  if(!(active||late)||!owner||!folder||!source||!BFDirectWrapperOK(l)||!source.window||
     source.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(source)||
     folder!=BFGeometryFolder||DFGet(DFGet(source,"icon"),"folder")!=folder||
     DFGet(a,"sourceLayer")!=source.layer){
    BFLog([NSString stringWithFormat:@"BOTTOM-Y SKIP run=%u active=%d late=%d",BFDirectRun,active,late]);return a;
  }
  SEL y=sel_registerName("appliesY"),set=sel_registerName("setAppliesY:");
  if(!LPBoolGetter(a,y)||!LPBoolRead(a,y)){BFLog(@"BOTTOM-Y SKIP original Y absent/off");return a;}
  CAAnimation *copy=[a copy];
  if(!copy||copy==a||object_getClass(copy)!=LPMatchClass||DFGet(copy,"sourceLayer")!=source.layer||
     !LPBoolGetter(copy,y)||!LPBoolSetter(copy,set)){BFLog(@"BOTTOM-Y COPY-SKIP");return a;}
  // The native-side correction already uses this copy contract. Do not
  // separately retain or inspect delegate pointers just for diagnostics.
  SEL other[]={sel_registerName("appliesX"),sel_registerName("appliesRotation"),sel_registerName("appliesScale")};
  for(unsigned i=0;i<3;i++)if(!LPBoolGetter(a,other[i])||!LPBoolGetter(copy,other[i])||LPBoolRead(a,other[i])!=LPBoolRead(copy,other[i]))return a;
  LPBoolWrite(copy,set,NO);if(LPBoolRead(copy,y))return a;
  for(unsigned i=0;i<3;i++)if(LPBoolRead(a,other[i])!=LPBoolRead(copy,other[i]))return a;
  BFLog([NSString stringWithFormat:@"BOTTOM-Y APPLIED run=%u Y=1->0",BFDirectRun]);return copy;
 }@catch(NSException *e){return a;}
}
