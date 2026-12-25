#pragma once
// Diagnostic only. BF8 real rendered behavior stays exactly as before.
// Capture native child-layer motions and the actual Dock source chain,
// including prepare phase (where native zoom may build flying proxies).
static BOOL BFResearchActive;
static unsigned BFResearchSerial,BFResearchCount;
static __weak id BFResearchAnimator;
static __weak UIView *BFResearchSource;
static NSMutableString *BFResearchLog;
static NSHashTable<CALayer*> *BFResearchLayers;
static NSString *BFResearchLayerPath(CALayer *l){
 NSMutableArray *a=[NSMutableArray array];
 for(unsigned i=0;l&&i<9;i++,l=l.superlayer){
  NSString *name=l.delegate?NSStringFromClass([l.delegate class]):NSStringFromClass(l.class);
  [a addObject:[NSString stringWithFormat:@"%@:%p",name,l]];
 }
 return [a componentsJoinedByString:@"/"];
}
static NSString *BFResearchAnimation(CAAnimation *a,unsigned depth){
 if(!a||depth>2)return @"-";
 NSMutableString *r=[NSMutableString stringWithFormat:@"%@ duration=%.5f begin=%.5f speed=%.3f",
    NSStringFromClass(a.class),a.duration,a.beginTime,a.speed];
 if([a isKindOfClass:CAPropertyAnimation.class]){
  CAPropertyAnimation *p=(CAPropertyAnimation*)a;
  [r appendFormat:@" kp=%@ add=%d",p.keyPath,p.additive];
 }
 if([a isKindOfClass:CABasicAnimation.class]){
  CABasicAnimation *b=(CABasicAnimation*)a;
  [r appendFormat:@" from=%@ to=%@ by=%@",b.fromValue,b.toValue,b.byValue];
 }else if([a isKindOfClass:CAKeyframeAnimation.class]){
  CAKeyframeAnimation *k=(CAKeyframeAnimation*)a;
  [r appendFormat:@" frames=%lu first=%@ last=%@ path=%d",(unsigned long)k.values.count,k.values.firstObject,k.values.lastObject,k.path!=NULL];
 }else if([a isKindOfClass:CAAnimationGroup.class]){
  NSArray *children=((CAAnimationGroup*)a).animations;
  [r appendFormat:@" group=%lu",(unsigned long)children.count];
  for(NSUInteger i=0;i<MIN(children.count,10u);i++)[r appendFormat:@" [%@]",BFResearchAnimation(children[i],depth+1)];
 }else if([NSStringFromClass(a.class) containsString:@"MatchMove"]){
  for(NSString *name in @[@"appliesX",@"appliesY",@"appliesScale",@"appliesRotation"]){
   SEL s=NSSelectorFromString(name);
   if(LPBoolGetter(a,s))[r appendFormat:@" %@=%d",name,LPBoolRead(a,s)];
  }
  id source=DFGet(a,"sourceLayer");
  if([source isKindOfClass:CALayer.class])[r appendFormat:@" source=%@",BFResearchLayerPath(source)];
 }
 return r;
}
static void BFResearchObserve(CALayer *l,CAAnimation *a,NSString *key){
 if(!BFResearchActive||!l||!a||BFResearchCount>=950)return;
 @try{
  BOOL first=![BFResearchLayers containsObject:l];
  [BFResearchLayers addObject:l];++BFResearchCount;
  if(first)[BFResearchLog appendFormat:@"LAYER %p path=%@ %@\n",l,BFResearchLayerPath(l),BFTraceLayer(l)];
  [BFResearchLog appendFormat:@"ANIM %p key=%@ %@\n",l,key,BFResearchAnimation(a,0)];
 }@catch(NSException *e){}
}
static NSString *BFResearchOpacity(CALayer *l){
 if(!l)return @"nil";
 CALayer *p=l.presentationLayer;
 return [NSString stringWithFormat:@"%@:%p hidden=%d/%d alpha=%.3f/%.3f bounds=%@ pos=%@/%@ keys=%@",
 NSStringFromClass([l.delegate class]),l,l.hidden,p?p.hidden:l.hidden,l.opacity,p?p.opacity:l.opacity,
 NSStringFromCGRect(l.bounds),NSStringFromCGPoint(l.position),NSStringFromCGPoint(p?p.position:l.position),l.animationKeys];
}
static UIView *BFResearchImage(UIView *v){
 id image=DFGet(v,"iconImageView");
 if([image isKindOfClass:UIView.class]&&[image isDescendantOfView:v])return image;
 for(UIView *child in v.subviews)if([NSStringFromClass(child.class) containsString:@"IconImageView"])return child;
 return nil;
}
static void BFResearchSample(unsigned serial,int ms){
 if(serial!=BFResearchSerial)return;
 @try{
  UIView *v=BFResearchSource,*image=BFResearchImage(v);
  NSMutableString *r=[NSMutableString stringWithFormat:@"SLOT run=%u +%dms source=%@ image=%@",serial,ms,BFTraceRect(v),BFTraceRect(image)];
  for(CALayer *l=image?image.layer:v.layer;l;l=l.superlayer){
   [r appendFormat:@"\n  %@",BFResearchOpacity(l)];
   if(l==v.window.layer)break;
  }
  for(UIView *child in image.subviews)if([child isKindOfClass:UIImageView.class])
   [r appendFormat:@"\n  TILE %@",BFResearchOpacity(child.layer)];
  UIView *root=v.superview;unsigned siblings=0;
  for(UIView *child in root.subviews){
   if(child==v||![child isKindOfClass:objc_getClass("SBIconView")])continue;
   [r appendFormat:@"\n  NEIGHBOR %@ %@",BFTraceRect(child),BFResearchOpacity(child.layer)];
   if(++siblings>=2)break;
  }
  BFLog(r);
  // Track up to 16 actually animated child views; class and layer identity
  // link the live presentation coordinates to the ANIM records above.
  NSMutableString *p=[NSMutableString stringWithFormat:@"LIVE run=%u +%dms",serial,ms];
  unsigned n=0;
  for(CALayer *l in BFResearchLayers.allObjects){
   NSString *name=NSStringFromClass([l.delegate class]);
   if(![name containsString:@"Icon"]&&![name containsString:@"Zoom"]&&![name containsString:@"TouchPassThrough"]&&![name containsString:@"Folder"])continue;
   CALayer *live=l.presentationLayer;
   if(!live)continue;
   [p appendFormat:@"\n  %p %@ pres=%@",l,name,BFTraceLayer(live)];
   if(++n>=16)break;
  }
  if(n)BFLog(p);
 }@catch(NSException *e){}
}
static BOOL BFResearchBegin(id animator,BOOL preparing,BOOL closing,BOOL rapid){
 return NO; // B14 only synchronous scalar logs, no detached layer inspection
 if(!rapid||BFResearchActive||BFResearchSerial>=3||!BFInstalled||!BFConfigSeen||!NSThread.isMainThread)return NO;
 @try{
  UIView *v=DFSource(animator);
  if(!v)v=DFGet(animator,"_referenceFolderIconView");
  if(![v isKindOfClass:objc_getClass("SBIconView")])v=DFGet(animator,"targetIconView");
  if(![v isKindOfClass:objc_getClass("SBIconView")]||!v.window||v.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(v)||
     !BFLaunchFolderEligible(DFGet(DFGet(v,"icon"),"folder")))return NO;
  BFResearchActive=YES;BFResearchAnimator=animator;BFResearchSource=v;
  BFResearchCount=0;BFResearchLog=[NSMutableString string];BFResearchLayers=[NSHashTable weakObjectsHashTable];++BFResearchSerial;
  BFLog([NSString stringWithFormat:@"RESEARCH run=%u %@ close=%d side=%d source=%p",BFResearchSerial,preparing?@"PREPARE":@"PERFORM",closing,gDockSideApplied,v.layer]);
  BFResearchSample(BFResearchSerial,-1);
  return YES;
 }@catch(NSException *e){BFResearchActive=NO;return NO;}
}
static void BFResearchEnd(id animator,BOOL scope,BOOL preparing){
 if(!scope||!BFResearchActive||BFResearchAnimator!=animator)return;
 BFResearchActive=NO;
 @try{
  BFLog([NSString stringWithFormat:@"RECORD run=%u count=%u\n%@",BFResearchSerial,BFResearchCount,BFResearchLog]);
  BFResearchLog=nil;
  unsigned serial=BFResearchSerial;
  BFResearchSample(serial,0);
  if(preparing)return;
  const int ms[]={17,33,67,100,150,200,250,350,500,650};
  for(unsigned i=0;i<sizeof(ms)/sizeof(ms[0]);i++){
   int t=ms[i];dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)t*NSEC_PER_MSEC),dispatch_get_main_queue(),^{BFResearchSample(serial,t);});
  }
 }@catch(NSException *e){}
}
