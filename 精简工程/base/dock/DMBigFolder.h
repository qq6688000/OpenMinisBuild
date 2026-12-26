// BigFolder21. Test only on iPad mini 5, iPadOS 17.1.1.
// Map native ordinary-folder grid and list size together. No icon relocation,
// no fake icons, no custom zoom, no calls to save or reset the Home layout.
#pragma once
#include "DMBigFolderRule.h"
#include "DMLibraryFadeMotion.h"
#import <sys/sysctl.h>
static BOOL BFInstalled, BFConfigSeen;
static Class BFOrdinaryFolder, BFConfigClass;
typedef struct { unsigned short columns,rows; } BFGrid;
static const void *BFConfigKey=&BFConfigKey;
// Release R2: silence the sink only. Do not suppress evaluation of any
// B21 call arguments. Layout/fade logic is otherwise byte-for-byte B21.
static inline void BFLog(NSString *s){ (void)s; }
static BOOL BFMethod(Class c,const char*s,const char*ret,unsigned n,const char*arg){
 Method m=c?class_getInstanceMethod(c,sel_registerName(s)):NULL;
 if(!m||method_getNumberOfArguments(m)!=n)return NO;
 char r[128]={0},a[128]={0};method_getReturnType(m,r,sizeof r);
 if(strcmp(r,ret)!=0)return NO;
 if(arg){method_getArgumentType(m,2,a,sizeof a);if(strcmp(a,arg)!=0)return NO;}
 return YES;
}
static BOOL BFGridMethod(Class c,const char*s,BOOL classArg){
 Method m=c?class_getInstanceMethod(c,sel_registerName(s)):NULL;
 if(!m||method_getNumberOfArguments(m)!=(classArg?3:2))return NO;
 char r[128]={0},a[16]={0};method_getReturnType(m,r,sizeof r);
 if(strcmp(r,"{SBHIconGridSize=SS}"))return NO;
 if(classArg){method_getArgumentType(m,2,a,sizeof a);if(strcmp(a,"#"))return NO;}
 return YES;
}
static BOOL BFDevice(void){
 NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
 if(v.majorVersion!=17||v.minorVersion!=1||v.patchVersion!=1)return NO;
 char model[64]={0};size_t n=sizeof model;
 return sysctlbyname("hw.machine",model,&n,NULL,0)==0&&(!strcmp(model,"iPad11,1")||!strcmp(model,"iPad11,2"));
}
static BOOL BFEnabled(void){return BFInstalled;} // capacity is a respring-time choice; never toggled halfway through model construction.
static CGSize BFCurrentSize(void){
 // Only called from native UI geometry, not the constructor.
 if(gDMInCtor)return CGSizeZero;
 CGRect r=UIScreen.mainScreen.bounds; BFSize p=BFPanel(r.size.width,r.size.height);
 return CGSizeMake(p.width,p.height);
}
static NSUInteger BFGetCount(id o,const char*s){return ((NSUInteger(*)(id,SEL))objc_msgSend)(o,sel_registerName(s));}
static void BFSetCount(id o,const char*s,NSUInteger n){((void(*)(id,SEL,NSUInteger))objc_msgSend)(o,sel_registerName(s),n);}
// The actual configured layout already exists when the model asks for capacity.
static __thread BOOL BFPreparing;
static id BFLocation(void){
 static NSString*location;
 if(location)return location;
 Class v=objc_getClass("SBFloatyFolderView");
 if(!BFMethod(object_getClass(v),"defaultIconLocation","@",2,NULL))return nil;
 id value=((id(*)(id,SEL))objc_msgSend)(v,sel_registerName("defaultIconLocation"));
 if(![value isKindOfClass:NSString.class])return nil;
 NSString*lower=[value lowercaseString];
 if(![lower containsString:@"folder"]||[lower containsString:@"root"]||[lower containsString:@"library"]||[lower containsString:@"dock"]||[lower containsString:@"today"]||[lower containsString:@"widget"])return nil;
 location=[value copy];BFLog([NSString stringWithFormat:@"native folder icon location=%@",location]);return location;
}
static BOOL BFActualConfig(id config){
 if(![config isKindOfClass:BFConfigClass])return NO;
 Class cls=object_getClass(config);
 const char*gets[]={"numberOfPortraitColumns","numberOfPortraitRows","numberOfLandscapeColumns","numberOfLandscapeRows"};
 const char*sets[]={"setNumberOfPortraitColumns:","setNumberOfPortraitRows:","setNumberOfLandscapeColumns:","setNumberOfLandscapeRows:"};
 for(int j=0;j<4;j++)if(!BFMethod(cls,gets[j],"Q",2,NULL)||!BFMethod(cls,sets[j],"v",3,"Q"))return NO;
 return YES;
}
static BOOL BFConfigApply(id config){
 if(!BFEnabled()||!BFActualConfig(config))return NO;
 NSUInteger pc=BFGetCount(config,"numberOfPortraitColumns"),pr=BFGetCount(config,"numberOfPortraitRows"),
            lc=BFGetCount(config,"numberOfLandscapeColumns"),lr=BFGetCount(config,"numberOfLandscapeRows");
 if(objc_getAssociatedObject(config,BFConfigKey)&&BFExpandedGrid((unsigned)pc,(unsigned)pr,(unsigned)lc,(unsigned)lr))return YES;
 if(!BFStockGridSupported((unsigned)pc,(unsigned)pr,(unsigned)lc,(unsigned)lr)&&!BFPreviousGrid((unsigned)pc,(unsigned)pr,(unsigned)lc,(unsigned)lr)){
   static unsigned skips;if(skips++<10)BFLog([NSString stringWithFormat:@"actual configuration skipped portrait=%lux%lu landscape=%lux%lu",pc,pr,lc,lr]);return NO;
 }
 BFSetCount(config,"setNumberOfPortraitColumns:",BFCols);BFSetCount(config,"setNumberOfPortraitRows:",BFRows);
 BOOL inherits=(lc==0&&lr==0);
 if(!inherits){BFSetCount(config,"setNumberOfLandscapeColumns:",BFLandscapeCols);BFSetCount(config,"setNumberOfLandscapeRows:",BFLandscapeRows);}
 BOOL ok=BFGetCount(config,"numberOfPortraitColumns")==BFCols&&BFGetCount(config,"numberOfPortraitRows")==BFRows&&
 BFGetCount(config,"numberOfLandscapeColumns")== (inherits?0:BFLandscapeCols)&&BFGetCount(config,"numberOfLandscapeRows")== (inherits?0:BFLandscapeRows);
 if(!ok){
  BFSetCount(config,"setNumberOfPortraitColumns:",pc);BFSetCount(config,"setNumberOfPortraitRows:",pr);
  if(!inherits){BFSetCount(config,"setNumberOfLandscapeColumns:",lc);BFSetCount(config,"setNumberOfLandscapeRows:",lr);}
  BFLog(@"native configuration readback failed: restored stock");return NO;
 }
 objc_setAssociatedObject(config,BFConfigKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 BFConfigSeen=YES;BFLog([NSString stringWithFormat:@"actual folder configuration portrait=%lux%lu landscape=%lux%lu -> portrait 6x8 verified; landscape=%@",pc,pr,lc,lr,inherits?@"native 0x0 preserved":@"8x6 explicit"]);return YES;
}
static BOOL BFLayoutApply(id layout){
 id config=DFGet(layout,"layoutConfiguration");
 if(!BFActualConfig(config)){
  static unsigned misses;if(misses++<10)BFLog([NSString stringWithFormat:@"actual layout=%@ config=%@ not compatible",NSStringFromClass([layout class]),NSStringFromClass([config class])]);return NO;
 }
 return BFConfigApply(config);
}
static id (*BFLayout0)(id,SEL,id);
static id BFLayout(id self,SEL sel,id location){
 id out=BFLayout0(self,sel,location);
 if(BFEnabled()&&[location isKindOfClass:NSString.class]&&[[location lowercaseString] containsString:@"folder"]&&[location isEqual:BFLocation()]){
   @try{BFLayoutApply(out);}@catch(NSException*e){BFLog(@"layout configuration exception: native");}
 }
 return out;
}
static BOOL BFPrepareProvider(id provider){
 if(!BFEnabled()||BFPreparing)return NO;
 if(!provider){static unsigned n;if(n++<8)BFLog(@"provider not yet available");return NO;}
 id location=BFLocation();
 if(!location||!BFMethod(object_getClass(provider),"layoutForIconLocation:","@",3,"@")){static unsigned n;if(n++<8)BFLog([NSString stringWithFormat:@"provider location/ABI unavailable class=%@",NSStringFromClass([provider class])]);return NO;}
 BFPreparing=YES;BOOL result=NO;
 @try{
  id layout=((id(*)(id,SEL,id))objc_msgSend)(provider,sel_registerName("layoutForIconLocation:"),location);
  result=BFLayoutApply(layout);
 }@catch(NSException*e){BFLog(@"actual provider query failed: native");}
 @finally{BFPreparing=NO;}
 static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"prepare provider=%@ result=%d",NSStringFromClass([provider class]),result]);
 return result;
}
static CGSize (*BFSpacing0)(id,SEL);
static CGSize BFSpacing(id self,SEL sel){
 CGSize stock=BFSpacing0(self,sel);
 if(!BFEnabled()||!objc_getAssociatedObject(self,BFConfigKey))return stock;
 CGSize large=BFCurrentSize();
 return large.width>0&&large.height>0?large:stock;
}
static BFGrid BFGridFor(Class folder,BFGrid native,BOOL verified){
 if(!BFEnabled()||folder!=BFOrdinaryFolder)return native;
 if(native.columns==BFCols&&native.rows==BFRows)return native;
 if(!verified||!BFConfigSeen){static unsigned early;if(early++<10)BFLog([NSString stringWithFormat:@"model grid=%ux%u provider unverified: stock",native.columns,native.rows]);return native;}
 if(!((native.columns==4&&native.rows==4)||(native.columns==5&&native.rows==8)))return native;
 static unsigned count;if(count++<12)BFLog([NSString stringWithFormat:@"model native grid %ux%u -> %ux%u verified provider",native.columns,native.rows,BFCols,BFRows]);
 return (BFGrid){BFCols,BFRows};
}
static BFGrid (*BFManager0)(id,SEL,Class),(*BFModel0)(id,SEL,Class);
static BFGrid BFManagerGrid(id self,SEL sel,Class cls){
 if(!BFEnabled()||cls!=BFOrdinaryFolder||BFPreparing)return BFManager0(self,sel,cls);
 BOOL ready=BFPrepareProvider(DFGet(self,"listLayoutProvider"));
 BFGrid raw=BFManager0(self,sel,cls);
 if(!ready)ready=BFPrepareProvider(DFGet(self,"listLayoutProvider"));
 return BFGridFor(cls,raw,ready);
}
static BFGrid BFModelGrid(id self,SEL sel,Class cls){
 if(!BFEnabled()||cls!=BFOrdinaryFolder||BFPreparing)return BFModel0(self,sel,cls);
 id delegate=DFGet(self,"delegate");id provider=nil;
 if([delegate isKindOfClass:objc_getClass("SBHIconManager")])provider=DFGet(delegate,"listLayoutProvider");
 BOOL ready=BFPrepareProvider(provider);
 // Often native forwards to the manager getter, so preserve its already-verified result.
 BFGrid raw=BFModel0(self,sel,cls);
 if(!ready&&provider)ready=BFPrepareProvider(provider);
 return BFGridFor(cls,raw,ready);
}
static BOOL BFLaunchFolderEligible(id f){
 if(!BFInstalled||!BFConfigSeen||!gTweakOn||!NSThread.isMainThread||object_getClass(f)!=BFOrdinaryFolder)return NO;
 BFGrid g=((BFGrid(*)(id,SEL))objc_msgSend)(f,sel_registerName("listGridSize"));
 return g.columns==BFCols&&g.rows==BFRows;
}
__attribute__((visibility("hidden"))) extern BOOL DMBigFolderLaunchTile(UIView *icon,BOOL enabled);
static void BFLaunchRefresh(UIView *v){
 BOOL eligible=NO;
 if(BFInstalled&&BFConfigSeen&&gTweakOn&&v.window.screen==UIScreen.mainScreen&&DMIsDockIcon(v)&&!DMEditProxyIs(v)){
  id icon=DFGet(v,"icon");
  Class cls=objc_getClass("SBFolderIcon");
  if(cls&&[icon isKindOfClass:cls])eligible=BFLaunchFolderEligible(DFGet(icon,"folder"));
 }
 BOOL applied=DMBigFolderLaunchTile(v,eligible);
 if(eligible){static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"LAUNCH-TILE side=%d applied=%d",gDockSideApplied,applied]);}
}
static void BFLaunchFadePanel(void);
static BOOL BFExpandedFolderView(id self){
 if(!BFEnabled()||!BFConfigSeen||object_getClass(self)!=objc_getClass("SBFloatyFolderView"))return NO;
 id f=DFGet(self,"folder");
 if(object_getClass(f)!=BFOrdinaryFolder)return NO;
 BFGrid g=((BFGrid(*)(id,SEL))objc_msgSend)(f,sel_registerName("listGridSize"));
 return g.columns==BFCols&&g.rows==BFRows;
}
static CGSize BFDesiredSize(id self){
 CGSize large=BFCurrentSize();
 if(BFMethod(object_getClass(self),"orientation","q",2,NULL)){
  long long orient=((long long(*)(id,SEL))objc_msgSend)(self,sel_registerName("orientation"));
  CGSize d=UIScreen.mainScreen.bounds.size;
  if(orient==3||orient==4){BFSize r=BFPanel(MAX(d.width,d.height),MIN(d.width,d.height));large=CGSizeMake(r.width,r.height);}
  else if(orient==1||orient==2){BFSize r=BFPanel(MIN(d.width,d.height),MAX(d.width,d.height));large=CGSizeMake(r.width,r.height);}
 }
 return large;
}
static __weak UIView *BFTraceView;
static CGSize (*BFViewSize0)(id,SEL);
static CGSize BFViewSize(id self,SEL sel){
 CGSize stock=BFViewSize0(self,sel);
 if(!BFExpandedFolderView(self))return stock;
 BFTraceView=self;
 CGSize large=BFDesiredSize(self);
 if(!isfinite(stock.width)||!isfinite(stock.height)||stock.width<200||stock.height<200||large.width<=0)return stock;
 static unsigned calls;if(calls++<12)BFLog([NSString stringWithFormat:@"view native=%@ target=%@",NSStringFromCGSize(stock),NSStringFromCGSize(large)]);
 return large;
}
static BOOL BFOldPanel(CGSize s){return fabs(s.width-487)<2&&fabs(s.height-487)<2;}
static BOOL BFNewPanel(CGSize s,CGSize t){return fabs(s.width-t.width)<2&&fabs(s.height-t.height)<2;}
// The expanded frame actually returned to SpringBoard, keyed to this
// ordinary folder. Root coordinates are screen-upright on this device.
static __weak id BFGeometryFolder;
static CGRect BFGeometryPanel, BFGeometryRoot;
static CGRect (*BFScaling0)(id,SEL);
static CGRect BFScalingFrame(id self,SEL sel){
 CGRect stock=BFScaling0(self,sel);if(!BFExpandedFolderView(self))return stock;
 CGSize size=BFDesiredSize(self);CGRect bounds=[(UIView*)self bounds];
 static unsigned rawFrames;if(rawFrames++<30)BFLog([NSString stringWithFormat:@"scaling native=%@ root=%@ target=%@",NSStringFromCGRect(stock),NSStringFromCGRect(bounds),NSStringFromCGSize(size)]);
 if(size.width<=0||!BFOldPanel(stock.size)||bounds.size.width<700||bounds.size.height<700)return stock;
 BFRect r=BFOuterRect((BFRect){stock.origin.x,stock.origin.y,stock.size.width,stock.size.height},
   (BFRect){bounds.origin.x,bounds.origin.y,bounds.size.width,bounds.size.height},(BFSize){size.width,size.height});
 CGRect ans=CGRectMake(r.x,r.y,r.w,r.h);
 CGRect screen=UIScreen.mainScreen.coordinateSpace.bounds;
 if(fabs(bounds.size.width-screen.size.width)<1&&fabs(bounds.size.height-screen.size.height)<1){
  BFGeometryFolder=DFGet(self,"folder");BFGeometryPanel=ans;BFGeometryRoot=bounds;
  UIView *root=self;
  // Use the actual coordinate-space mapping when the view is attached;
  // during animation the clip lives temporarily under the zoom wrapper.
  if(root.window&&root.window.screen==UIScreen.mainScreen){
   CGRect world=[root convertRect:ans toCoordinateSpace:UIScreen.mainScreen.coordinateSpace];
   if(BFNewPanel(world.size,size)&&CGRectContainsRect(screen,world))BFGeometryPanel=world;
  }
 }
 static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"scaling frame %@ -> %@",NSStringFromCGRect(stock),NSStringFromCGRect(ans)]);
 return ans;
}

static BOOL BFExpandedZoomPivot(UIView *v,UIView *host,UIView *parent,CALayer *layer,CGPoint raw,
    DFPoint model,DFPoint presentation,DFPoint tap,double sx,double travel,BOOL closing,
    DFPoint *nativeOut,DFPoint *landingOut,DFPoint *pivotOut){
 if(!BFEnabled()||!BFConfigSeen||!NSThread.isMainThread||!DFValid(v)||!host||!parent)return NO;
 id f=DFGet(DFGet(v,"icon"),"folder");
 if(object_getClass(f)!=BFOrdinaryFolder||f!=BFGeometryFolder)return NO;
 BFGrid grid=((BFGrid(*)(id,SEL))objc_msgSend)(f,sel_registerName("listGridSize"));
 if(grid.columns!=BFCols||grid.rows!=BFRows)return NO;
 CGRect screen=host.window.screen.coordinateSpace.bounds,rect=BFGeometryPanel;
 if(screen.size.width<=screen.size.height||fabs(BFGeometryRoot.size.width-screen.size.width)>1||
    fabs(BFGeometryRoot.size.height-screen.size.height)>1||
    !CGRectContainsRect(screen,rect)||rect.size.width<=rect.size.height||rect.size.height<500)return NO;
 // Native scales the same square miniature independently by the panel's
 // width and height. Verify the live close-Y scale when it is available,
 // and decode the original miniature exactly against actual source coords.
 double sy=sx*rect.size.height/rect.size.width;
 CATransform3D matrix=layer.transform;
 if(!isfinite(sy)||sy<2||sy>50||
    (fabs(matrix.m22-1.)>.01&&fabs(matrix.m22-sy)>.02))return NO;
 CGPoint target=CGPointMake(CGRectGetMidX(rect),CGRectGetMidY(rect));
 CGPoint local=[parent convertPoint:target fromCoordinateSpace:host.window.screen.coordinateSpace];
 // Same prior rotated-coordinate error as the verified ordinary folder
 // repair, except the center is now the actual expanded panel center.
 CGPoint wrong=[host convertPoint:target toView:parent];
 BOOL ok=BFRectZoomPivot(model,presentation,tap,(DFPoint){raw.x,raw.y},
   (DFPoint){wrong.x,wrong.y},(DFPoint){local.x,local.y},sx,sy,gDockSideApplied,parent.bounds.size.width,travel,closing,nativeOut,landingOut,pivotOut);
 if(ok){
  DFPoint n=*nativeOut,land=*landingOut,p=*pivotOut;
  static unsigned count;if(count++<40)BFLog([NSString stringWithFormat:@"RECT-PIVOT side=%d close=%d panel=%@ sx=%.6f sy=%.6f raw=%@ wrong=%@ target=%@ native={%.4f,%.4f} landing={%.4f,%.4f} pivot={%.4f,%.4f}",
    gDockSideApplied,closing,NSStringFromCGRect(rect),sx,sy,NSStringFromCGPoint(raw),NSStringFromCGPoint(wrong),NSStringFromCGPoint(local),n.x,n.y,land.x,land.y,p.x,p.y]);
 }else{static unsigned misses;if(misses++<20)BFLog([NSString stringWithFormat:@"RECT-PIVOT no verified endpoint side=%d raw=%@ wrong=%@ target=%@ sx=%.6f sy=%.6f",gDockSideApplied,NSStringFromCGPoint(raw),NSStringFromCGPoint(wrong),NSStringFromCGPoint(local),sx,sy]);}
 return ok;
}

static CGFloat (*BFPageWidth0)(id,SEL);
static CGFloat BFPageWidth(id self,SEL sel){
 CGFloat stock=BFPageWidth0(self,sel);
 if(!BFExpandedFolderView(self))return stock;CGSize large=BFDesiredSize(self);
 if(large.width<=0||fabs(stock-487)>2)return stock;
 static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"page width %.2f -> %.2f",stock,large.width]);
 return large.width;
}
// Page rectangles are in the native scroll content coordinates. Do not
// recenter an enlarged page inside the old 487-point width/height.
static CGRect BFPageFrame(id self,CGRect native,CGRect page){
 if(!BFExpandedFolderView(self))return native;
 CGSize t=BFDesiredSize(self);if(t.width<=0)return native;
 if((fabs(page.size.width-487)>2&&fabs(page.size.width-t.width)>2)||
    (fabs(page.size.height-487)>2&&fabs(page.size.height-t.height)>2))return native;
 return (CGRect){page.origin,t};
}
static CGRect (*BFBackground0)(id,SEL,CGRect);
static CGRect BFBackgroundFrame(id self,SEL sel,CGRect page){
 CGRect old=BFBackground0(self,sel,page),r=BFPageFrame(self,old,page);
 if(!CGRectEqualToRect(old,r)){static unsigned n;if(n++<10)BFLog([NSString stringWithFormat:@"background page=%@ native=%@ new=%@",NSStringFromCGRect(page),NSStringFromCGRect(old),NSStringFromCGRect(r)]);}
 return r;
}
static CGRect (*BFListFrame0)(id,SEL,CGRect,NSUInteger);
static CGRect BFListFrame(id self,SEL sel,CGRect page,NSUInteger index){
 CGRect old=BFListFrame0(self,sel,page,index),r=BFPageFrame(self,old,page);
 if(!CGRectEqualToRect(old,r)){static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"list page %lu page=%@ native=%@ new=%@",(unsigned long)index,NSStringFromCGRect(page),NSStringFromCGRect(old),NSStringFromCGRect(r)]);}
 return r;
}
// Read-only measurement of the actual native folder list after layout.
static const void*BFObservedKey=&BFObservedKey;
static void BFCollectLive(UIView*v,NSUInteger depth,NSUInteger*budget,NSMutableString*report){
 if(!v||!*budget||depth>10)return;--*budget;
 NSString*c=NSStringFromClass([v class]);
 if([c isEqualToString:@"SBFloatyFolderScrollView"]&&[v isKindOfClass:UIScrollView.class]){UIScrollView*sv=(UIScrollView*)v;[report appendFormat:@" scroll=%@ content=%@ offset=%@",NSStringFromCGRect(sv.frame),NSStringFromCGSize(sv.contentSize),NSStringFromCGPoint(sv.contentOffset)];}
 if([c isEqualToString:@"SBFloatyFolderBackgroundClipView"]){
   [report appendFormat:@" clip=%@",NSStringFromCGRect(v.frame)];
 }
 if([v isKindOfClass:objc_getClass("SBIconListView")]&&[DFGet(v,"iconLocation") isEqual:BFLocation()]){
   NSUInteger cols=0,rows=0,cap=0;
   Class cls=object_getClass(v);
   if(BFMethod(cls,"iconColumnsForCurrentOrientation","Q",2,NULL))cols=BFGetCount(v,"iconColumnsForCurrentOrientation");
   if(BFMethod(cls,"iconRowsForCurrentOrientation","Q",2,NULL))rows=BFGetCount(v,"iconRowsForCurrentOrientation");
   if(BFMethod(cls,"maximumIconCount","Q",2,NULL))cap=BFGetCount(v,"maximumIconCount");
   id model=DFGet(v,"model");BFGrid g={0,0};
   if(BFGridMethod(object_getClass(model),"gridSize",NO))g=((BFGrid(*)(id,SEL))objc_msgSend)(model,sel_registerName("gridSize"));
   [report appendFormat:@" list visible=%lux%lu max=%lu model=%ux%u frame=%@",cols,rows,cap,g.columns,g.rows,NSStringFromCGRect(v.frame)];
   // B17: measure real native image positions only during live layout,
   // no asynchronous layer sampling or changes to rendering.
   static unsigned metrics;
   if(metrics<6&&cols==8&&rows==6){
    NSMutableArray<NSNumber*> *xs=[NSMutableArray array],*ys=[NSMutableArray array];
    CGSize imageSize=CGSizeZero;
    for(UIView *child in v.subviews){
     if(![child isKindOfClass:objc_getClass("SBIconView")]||child.hidden)continue;
     UIView *im=DFGet(child,"iconImageView");
     if(![im isKindOfClass:UIView.class]||![im isDescendantOfView:child])continue;
     CGRect ir=[im convertRect:im.bounds toView:v];if(CGRectIsEmpty(ir))continue;
     double x=CGRectGetMidX(ir),y=CGRectGetMidY(ir);
     BOOL seenX=NO,seenY=NO;for(NSNumber *a in xs)if(fabs(a.doubleValue-x)<1)seenX=YES;for(NSNumber *a in ys)if(fabs(a.doubleValue-y)<1)seenY=YES;
     if(!seenX)[xs addObject:@(x)];if(!seenY)[ys addObject:@(y)];
     imageSize=ir.size;
    }
    if(xs.count>=2&&ys.count>=2){
     ++metrics;[xs sortUsingSelector:@selector(compare:)];[ys sortUsingSelector:@selector(compare:)];
     BFLog([NSString stringWithFormat:@"GRID48 size=%@ pitch=%.3f,%.3f centersX=%@ centersY=%@",NSStringFromCGSize(imageSize),xs[1].doubleValue-xs[0].doubleValue,ys[1].doubleValue-ys[0].doubleValue,xs,ys]);
    }
   }
   return;
 }
 if([c containsString:@"IconView"]||[c containsString:@"IconImageView"])return;
 for(UIView*x in v.subviews)BFCollectLive(x,depth+1,budget,report);
}
static void BFFillExactChildren(UIView*v,CGSize target,unsigned depth,NSUInteger*budget){
 if(!v||!*budget||depth>8)return;--*budget;
 NSString*c=NSStringFromClass([v class]);
 BOOL eligible=[c isEqualToString:@"SBFloatyFolderBackgroundClipView"]||[c isEqualToString:@"SBFloatyFolderScrollView"]||[c isEqualToString:@"SBFolderBackgroundView"];
 if(eligible&&BFNewPanel(v.superview.bounds.size,target)&&BFOldPanel(v.frame.size)&&hypot(v.frame.origin.x,v.frame.origin.y)<1){
  [CATransaction begin];[CATransaction setDisableActions:YES];
  v.frame=(CGRect){v.frame.origin,target};[CATransaction commit];
  static unsigned n;if(n++<8)BFLog([NSString stringWithFormat:@"native expanded parent filled exact child %@",c]);
 }
 if([c containsString:@"IconView"]||[c containsString:@"IconImageView"])return;
 for(UIView*x in v.subviews)BFFillExactChildren(x,target,depth+1,budget);
}
// The native title remains an editable text field. Only a verified title
// outside the actual icon list and panel is repositioned; no label fonts or
// icon bounds are changed. Keep the native font family/weight.
static void BFTitleSmall(UIView *root,UIView *v,NSString *name,NSUInteger *budget,unsigned depth){
 if(!v||!*budget||depth>7)return;--*budget;
 NSString *cls=NSStringFromClass(v.class);
 if([cls containsString:@"IconList"]||[cls containsString:@"IconView"]||[cls containsString:@"IconImage"]||
    [cls containsString:@"FolderBackground"]||[cls containsString:@"FolderScroll"])return;
 BOOL field=[v isKindOfClass:UITextField.class],label=[v isKindOfClass:UILabel.class];
 if((field||label)&&v.superview){
  NSString *txt=field?((UITextField*)v).text:((UILabel*)v).text;
  UIFont *font=field?((UITextField*)v).font:((UILabel*)v).font;
  CGRect r=[v convertRect:v.bounds toView:root];CGRect b=root.bounds;
  BOOL named=name.length&&[txt isEqualToString:name];
  BOOL titleClass=[cls containsString:@"FolderTitle"]||[cls containsString:@"FolderName"];
  if((named||titleClass||field)&&font&&font.pointSize>=24&&
     fabs(CGRectGetMidX(r)-CGRectGetMidX(b))<b.size.width*.18&&CGRectGetMidY(r)<b.size.height*.20&&r.size.width>40){
   [UIView performWithoutAnimation:^{
    UIFont *small=[font fontWithSize:24];
    if(field)((UITextField*)v).font=small;else ((UILabel*)v).font=small;
    // B21: only portrait moves down 30pt; retain B20 landscape title.
    // The sixth row expands the logical panel upward as well as downward;
    // positioning the title relative to that new top would hit the menu bar.
    BFSize baseline=BFPanelBase(b.size.width,b.size.height);
    double titleHeight=baseline.height>0?baseline.height:BFDesiredSize(root).height;
    double titleY=BF21TitleY(CGRectGetMidY(b),titleHeight,b.size.width,b.size.height);
    CGPoint target=[v.superview convertPoint:CGPointMake(CGRectGetMidX(b),titleY) fromView:root];
    // Only move the child if the native parent permits the target center.
    if(!v.superview.clipsToBounds||CGRectContainsPoint(v.superview.bounds,target))v.center=target;
   }];
   static unsigned logs;if(logs++<8)BFLog([NSString stringWithFormat:@"TITLE-SMALL class=%@ native=%.1f new=24 center=%@",cls,font.pointSize,NSStringFromCGPoint([v convertPoint:CGPointMake(CGRectGetMidX(v.bounds),CGRectGetMidY(v.bounds)) toView:root])]);
   return;
  }
 }
 for(UIView *child in v.subviews)BFTitleSmall(root,child,name,budget,depth+1);
}
// B15 no-glass: retain the actual large clip and icon list geometry.
// Hide only the verified decorative native SBFolderBackgroundView, never
// the clip itself, scroll view, full-screen wallpaper blur or Dock tile.
static const void *BF15GlassKey=&BF15GlassKey;
static BOOL BF15HasIcons(UIView *v,unsigned d,unsigned *budget){
 if(!v||!*budget||d>10)return YES;--*budget;
 if([v isKindOfClass:objc_getClass("SBIconListView")]||[v isKindOfClass:objc_getClass("SBIconView")])return YES;
 for(UIView *child in v.subviews)if(BF15HasIcons(child,d+1,budget))return YES;
 return NO;
}

static UIView *BF18FolderAncestor(UIView *v){
 for(unsigned i=0;v&&i<16;i++,v=v.superview)
  if(object_getClass(v)==objc_getClass("SBFloatyFolderView"))return v;
 return nil;
}
static BOOL BF18GlassExpanded(UIView *root){
 if(!root||!BFEnabled()||!BFConfigSeen||
    (root.window&&root.window.screen!=UIScreen.mainScreen))return NO;
 id f=DFGet(root,"folder");if(object_getClass(f)!=BFOrdinaryFolder)return NO;
 BFGrid g=((BFGrid(*)(id,SEL))objc_msgSend)(f,sel_registerName("listGridSize"));
 return (g.columns==BFCols&&g.rows==BFRows)||(g.columns==BFLandscapeCols&&g.rows==BFLandscapeRows);
}
static void BF15GlassView(UIView *v,CGSize target,BOOL expanded){
 if(!NSThread.isMainThread||object_getClass(v)!=objc_getClass("SBFolderBackgroundView"))return;
 NSNumber *old=objc_getAssociatedObject(v,BF15GlassKey);
 BOOL parent=object_getClass(v.superview)==objc_getClass("SBFloatyFolderBackgroundClipView");
 UIView *root=parent?BF18FolderAncestor(v.superview):nil;
 unsigned budget=50;
 BOOL icons=parent&&BF15HasIcons(v,0,&budget);
 BOOL verified=BF18GlassExpanded(root);
 int action=BFGlassAction(parent,icons,root!=nil,verified,expanded&&BFNewPanel(v.bounds.size,target),old!=nil);
 if(action==BFGlassHide){
   BOOL wasHidden=v.layer.hidden;
   if(!old)objc_setAssociatedObject(v,BF15GlassKey,@(wasHidden),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
   if(!wasHidden){
    [CATransaction begin];[CATransaction setDisableActions:YES];v.layer.hidden=YES;[CATransaction commit];
    static unsigned n;if(n++<30)BFLog([NSString stringWithFormat:@"NOGLASS side=%d size=%@ ROT18 root=%d rehide=%d",gDockSideApplied,NSStringFromCGSize(v.bounds.size),verified,old!=nil]);
   }
 }else if(action==BFGlassRestore&&old){
   [CATransaction begin];[CATransaction setDisableActions:YES];v.layer.hidden=old.boolValue;[CATransaction commit];
   objc_setAssociatedObject(v,BF15GlassKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
}
// Reassert on actual native decoration lifecycle, including a new material
// instance or an independent clip layout during rotation. No timers,
// presentation/delegate reads, no hooks on general UIView/CALayer.
static __thread BOOL BF18GlassBusy;
static void BF18GlassSync(UIView *v){
 if(BF18GlassBusy||!NSThread.isMainThread||!BFInstalled)return;
 BF18GlassBusy=YES;
 @try{BF15GlassView(v,CGSizeZero,NO);}@catch(NSException *e){}
 @finally{BF18GlassBusy=NO;}
}
static void (*BF18GlassLayout0)(id,SEL),(*BF18GlassMove0)(id,SEL),(*BF18ClipLayout0)(id,SEL);
static void (*BF18GlassHidden0)(id,SEL,BOOL);
static void BF18GlassLayout(id self,SEL sel){BF18GlassLayout0(self,sel);BF18GlassSync(self);}
static void BF18GlassMove(id self,SEL sel){BF18GlassMove0(self,sel);BF18GlassSync(self);}
static void BF18GlassHidden(id self,SEL sel,BOOL hidden){BF18GlassHidden0(self,sel,hidden);BF18GlassSync(self);}
static void BF18ClipLayout(id self,SEL sel){
 BF18ClipLayout0(self,sel);
 if(object_getClass(self)==objc_getClass("SBFloatyFolderBackgroundClipView"))
  for(UIView *child in [(UIView*)self subviews])if(object_getClass(child)==objc_getClass("SBFolderBackgroundView"))BF18GlassSync(child);
}
static void BF15GlassScan(UIView *v,CGSize target,BOOL expanded,unsigned depth,unsigned *budget){
 if(!v||!*budget||depth>10)return;--*budget;
 if(object_getClass(v)==objc_getClass("SBFolderBackgroundView")){BF15GlassView(v,target,expanded);return;}
 if([v isKindOfClass:objc_getClass("SBIconListView")]||[v isKindOfClass:objc_getClass("SBIconView")])return;
 for(UIView *child in v.subviews)BF15GlassScan(child,target,expanded,depth+1,budget);
}
// B16: visual clipping only while a native expanded folder page is moving.
// Never alter scroll bounds/frame/contentSize, icon layout, hit testing or
// the screen/window clipping. Restore the original view clipping when
// a page settles or before the native folder opens/closes.
static const void *BF16ClipKey=&BF16ClipKey;
static unsigned BFLaunchFadeDepth;
static void BF16ClipMode(UIView *v,BOOL reveal){
 if(!v)return;
 NSArray *old=objc_getAssociatedObject(v,BF16ClipKey);
 if(reveal){
  if(!old){
   CALayer *mask=v.layer.mask;
   // Only remove an exact rectangular-sized shape mask from the verified
   // page container. Other masks (including wallpaper effects) stay intact.
   BOOL shape=[mask isKindOfClass:CAShapeLayer.class]&&
      fabs(mask.bounds.size.width-v.bounds.size.width)<2&&fabs(mask.bounds.size.height-v.bounds.size.height)<2;
   old=@[@(v.clipsToBounds),shape?mask:NSNull.null];
   objc_setAssociatedObject(v,BF16ClipKey,old,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
   static unsigned n;if(n++<20)BFLog([NSString stringWithFormat:@"PAGE-REVEAL %@ clip=%d mask=%@ bounds=%@",NSStringFromClass(v.class),v.clipsToBounds,mask?NSStringFromClass(mask.class):@"nil",NSStringFromCGRect(v.bounds)]);
  }
  [CATransaction begin];[CATransaction setDisableActions:YES];
  v.clipsToBounds=NO;
  if(old[1]!=NSNull.null&&v.layer.mask==old[1])v.layer.mask=nil;
  [CATransaction commit];
 }else if(old){
  [CATransaction begin];[CATransaction setDisableActions:YES];
  v.clipsToBounds=[old[0] boolValue];
  if(old[1]!=NSNull.null&&!v.layer.mask)v.layer.mask=old[1];
  [CATransaction commit];
  objc_setAssociatedObject(v,BF16ClipKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
}
static void BF16RestoreTree(UIView *v,unsigned depth,unsigned *budget){
 if(!v||!*budget||depth>10)return;--*budget;
 BF16ClipMode(v,NO);
 if([v isKindOfClass:objc_getClass("SBIconListView")]||[v isKindOfClass:objc_getClass("SBIconView")])return;
 for(UIView *child in v.subviews)BF16RestoreTree(child,depth+1,budget);
}
static void BF16PageSync(UIScrollView *sv){
 if(!NSThread.isMainThread||object_getClass(sv)!=objc_getClass("SBFloatyFolderScrollView"))return;
 UIView *clip=sv.superview,*root=nil;
 for(UIView *v=clip;v;v=v.superview){
  if(object_getClass(v)==objc_getClass("SBFloatyFolderView")){root=v;break;}
 }
 CGSize target=root?BFDesiredSize(root):CGSizeZero;
 BOOL verified=root&&root.window&&root.window.screen==UIScreen.mainScreen&&BFExpandedFolderView(root)&&
     object_getClass(clip)==objc_getClass("SBFloatyFolderBackgroundClipView")&&
     BFNewPanel(sv.bounds.size,target)&&BFNewPanel(clip.bounds.size,target)&&
     root.bounds.size.width>target.width+2&&sv.contentSize.width>1.5*target.width;
 double page=target.width,offset=sv.contentOffset.x;
 BOOL moving=verified&&!BFLaunchFadeDepth&&isfinite(offset)&&page>0&&
      (sv.isDragging||sv.isDecelerating||fabs(offset-round(offset/page)*page)>.5);
 // Clip parent can be the native same-size plain grouping container. Only
 // its visual clipping is relaxed, and only with exact verified ancestry.
 UIView *group=clip.superview;
 BOOL groupOK=group&&group!=root&&object_getClass(group)==UIView.class&&BFNewPanel(group.bounds.size,target);
 BF16ClipMode(sv,moving);
 if(object_getClass(clip)==objc_getClass("SBFloatyFolderBackgroundClipView"))BF16ClipMode(clip,moving);
 if(group&&(groupOK||objc_getAssociatedObject(group,BF16ClipKey)))BF16ClipMode(group,moving&&groupOK);
}
static void (*BF16ScrollLayout0)(id,SEL);
static void BF16ScrollLayout(id self,SEL sel){
 BF16ScrollLayout0(self,sel);
 @try{BF16PageSync((UIScrollView*)self);}@catch(NSException *e){}
}
static void BF16SyncTree(UIView *v,unsigned depth,unsigned *budget){
 if(!v||!*budget||depth>10)return;--*budget;
 if(object_getClass(v)==objc_getClass("SBFloatyFolderScrollView")){BF16PageSync((UIScrollView*)v);return;}
 if([v isKindOfClass:objc_getClass("SBIconListView")]||[v isKindOfClass:objc_getClass("SBIconView")])return;
 for(UIView *child in v.subviews)BF16SyncTree(child,depth+1,budget);
}

// B18 portrait cold-open: a stale landscape coordinate mapping can place
// eight logical cells into six visual columns. Correct the native
// orientation query only when the actual live folder and screen both agree
// on portrait; then let SpringBoard perform its own native icon layout.
static __thread BOOL BF18Checking, BF18RelayoutBusy;
static const void *BF18TryKey=&BF18TryKey;

// Real portrait grid ownership lasts through the native prepare/perform
// scope, even after SpringBoard reparents its list under the temporary
// zoom wrapper. Do not require a normal folder root in that exact scope.
static int BF18PortraitScope(UIView *list){
 if(BF18Checking||!NSThread.isMainThread||!BFInstalled||!BFConfigSeen||
    ![list isKindOfClass:objc_getClass("SBIconListView")]||
    (list.window&&list.window.screen!=UIScreen.mainScreen))return 0;
 CGSize screen=UIScreen.mainScreen.bounds.size;
 if(screen.width>=screen.height||screen.width<700||screen.height<700)return 0;
 BF18Checking=YES;int result=0;
 @try{
  UIView *root=BF18FolderAncestor(list.superview);
  BOOL live=NO;int o=1;
  if(root&&BF18GlassExpanded(root)){
   CGSize b=root.bounds.size;
   if(b.width<b.height&&fabs(b.width-screen.width)<2&&fabs(b.height-screen.height)<2&&
      BFMethod(object_getClass(root),"orientation","q",2,NULL)){
     long long r=((long long(*)(id,SEL))objc_msgSend)(root,sel_registerName("orientation"));
     if(r==1||r==2){o=(int)r;live=YES;}
   }
  }
  // Only the verified ordinary Dock folder animator raises BFLaunchFadeDepth.
  // Its detached/reparented native list can be queried before a parent
  // exists. No global orientation changes and no changes during actual
  // system rotation outside that open/close scope.
  BOOL transition=BFLaunchFadeDepth>0;
  if((live||transition)&&[DFGet(list,"iconLocation") isEqual:BFLocation()]&&
     list.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionLeftToRight){
    id model=DFGet(list,"model");
    if(BFGridMethod(object_getClass(model),"gridSize",NO)){
      BFGrid g=((BFGrid(*)(id,SEL))objc_msgSend)(model,sel_registerName("gridSize"));
      if((g.columns==BFCols&&g.rows==BFRows)||(g.columns==BFLandscapeCols&&g.rows==BFLandscapeRows))result=o;
    }
  }
 }@catch(NSException *e){}@finally{BF18Checking=NO;}
 return result;
}
static long long (*BF18LayoutOrientation0)(id,SEL);
static long long BF18LayoutOrientation(id self,SEL sel){
 long long raw=BF18LayoutOrientation0(self,sel);
 if(raw!=3&&raw!=4)return raw;
 int p=BF18PortraitScope(self);
 if(!p)return raw;
 static unsigned n;if(n++<12)BFLog([NSString stringWithFormat:@"PORTRAIT18 native orientation=%lld -> %d",raw,p]);
 return BFPortraitOrientation((int)raw,YES,p);
}

static const void *BF19MappedKey=&BF19MappedKey;
static BF19Coord (*BF19CoordOrient0)(id,SEL,unsigned long long,long long);
static BF19Coord (*BF19CoordIndex0)(id,SEL,unsigned long long);
static BF19Coord (*BF19CoordIcon0)(id,SEL,id);
static unsigned long long (*BF19IndexOrient0)(id,SEL,BF19Coord,long long);
static BOOL BF19CoordEncoding(const char *t){return t&&(!strcmp(t,"{SBIconCoordinate=qq}")||!strcmp(t,"{SBIconCoordinate=QQ}"));}
static BOOL BF19CoordABI(Class c,const char *selector,unsigned n,const char *arg1,const char *arg2,BOOL returnsCoord){
 Method m=c?class_getInstanceMethod(c,sel_registerName(selector)):NULL;
 if(!m||method_getNumberOfArguments(m)!=n)return NO;
 char ret[128]={0},a[128]={0},b[128]={0};
 method_getReturnType(m,ret,sizeof ret);method_getArgumentType(m,2,a,sizeof a);
 if(n>3)method_getArgumentType(m,3,b,sizeof b);
 return (returnsCoord?BF19CoordEncoding(ret):!strcmp(ret,"Q"))&&
    (arg1? !strcmp(a,arg1):BF19CoordEncoding(a))&&(!arg2||!strcmp(b,arg2));
}
static BF19Coord BF19MapCoord(UIView *list,BF19Coord raw,unsigned long long index,const char *path){
 if(index>=48||raw.row!=(long long)(index/8+1)||raw.col!=(long long)(index%8+1))return raw;
 int changed=0;
 BF19Coord fixed=BF19PortraitCoord(raw,index,BF18PortraitScope(list)!=0,&changed);
 if(changed){
  objc_setAssociatedObject(list,BF19MappedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  static unsigned n;if(n++<24)BFLog([NSString stringWithFormat:@"PORTRAIT19 coordinate %s index=%llu native=%lld,%lld -> %lld,%lld scope=%u",path,index,raw.row,raw.col,fixed.row,fixed.col,BFLaunchFadeDepth]);
 }
 return fixed;
}
static BF19Coord BF19CoordOrient(id self,SEL sel,unsigned long long index,long long orient){
 BF19Coord raw=BF19CoordOrient0(self,sel,index,orient);
 return BF19MapCoord(self,raw,index,"orientation");
}
static BF19Coord BF19CoordIndex(id self,SEL sel,unsigned long long index){
 BF19Coord raw=BF19CoordIndex0(self,sel,index);
 return BF19MapCoord(self,raw,index,"index");
}
static BF19Coord BF19CoordIcon(id self,SEL sel,id icon){
 BF19Coord raw=BF19CoordIcon0(self,sel,icon);
 if(!BF18PortraitScope(self)||!BFMethod(object_getClass(self),"indexOfIcon:","Q",3,"@"))return raw;
 unsigned long long index=((unsigned long long(*)(id,SEL,id))objc_msgSend)(self,sel_registerName("indexOfIcon:"),icon);
 return BF19MapCoord(self,raw,index,"icon");
}
static unsigned long long BF19IndexOrient(id self,SEL sel,BF19Coord coord,long long orient){
 unsigned long long raw=BF19IndexOrient0(self,sel,coord,orient);
 // Match inverse only after the same actual list demonstrated the exact
 // stale forward map. No model data or saved folder ordering is touched.
 if(!objc_getAssociatedObject(self,BF19MappedKey)||!BF18PortraitScope(self))return raw;
 return BF19PortraitIndex(raw,coord,YES);
}
static BOOL BF18Overlap(UIView *list){
 CGRect cells[48];unsigned count=0;
 for(UIView *v in list.subviews){
  if(count==48)break;
  if(![v isKindOfClass:objc_getClass("SBIconView")]||v.hidden)continue;
  UIView *im=DFGet(v,"iconImageView");
  if(![im isKindOfClass:UIView.class]||![im isDescendantOfView:v])continue;
  CGRect r=[im convertRect:im.bounds toView:list];
  if(CGRectIsEmpty(r)||r.size.width<20||r.size.height<20)continue;
  for(unsigned j=0;j<count;j++){
   CGRect a=cells[j];
   if(fabs(CGRectGetMidY(a)-CGRectGetMidY(r))<3&&
      fabs(CGRectGetMidX(a)-CGRectGetMidX(r))<.72*fmin(a.size.width,r.size.width))return YES;
  }
  cells[count++]=r;
 }
 return NO;
}
static void BF18PortraitRepair(UIView *list){
 if(BF18RelayoutBusy||BFLaunchFadeDepth||!NSThread.isMainThread)return;
 int o=BF18PortraitScope(list);
 if(!o){
  // Reset the small per-view attempt budget once the list leaves portrait.
  if(objc_getAssociatedObject(list,BF18TryKey))objc_setAssociatedObject(list,BF18TryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return;
 }
 UIView *root=BF18FolderAncestor(list.superview);if(!root||!list.window)return;
 CGSize t=BFDesiredSize(root);
 if(!BFNewPanel(list.bounds.size,t))return;
 Class c=object_getClass(list);
 if(!BFMethod(c,"iconColumnsForCurrentOrientation","Q",2,NULL)||!BFMethod(c,"iconRowsForCurrentOrientation","Q",2,NULL))return;
 unsigned cols=(unsigned)BFGetCount(list,"iconColumnsForCurrentOrientation"),rows=(unsigned)BFGetCount(list,"iconRowsForCurrentOrientation");
 unsigned tries=[objc_getAssociatedObject(list,BF18TryKey) unsignedIntValue];
 BOOL overlap=BF18Overlap(list);
 if(!BFPortraitRelayout(YES,cols,rows,overlap,tries))return;
 if(!BFMethod(c,"layoutIconsNow","v",2,NULL))return;
 objc_setAssociatedObject(list,BF18TryKey,@(tries+1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 BF18RelayoutBusy=YES;
 @try{
  [UIView performWithoutAnimation:^{
   if(BFMethod(c,"setIconsNeedLayout","v",2,NULL))((void(*)(id,SEL))objc_msgSend)(list,sel_registerName("setIconsNeedLayout"));
   ((void(*)(id,SEL))objc_msgSend)(list,sel_registerName("layoutIconsNow"));
  }];
  static unsigned n;if(n++<20)BFLog([NSString stringWithFormat:@"PORTRAIT18 relayout orient=%d grid=%ux%u overlap=%d -> %lux%lu overlap=%d attempt=%u",o,cols,rows,overlap,BFGetCount(list,"iconColumnsForCurrentOrientation"),BFGetCount(list,"iconRowsForCurrentOrientation"),BF18Overlap(list),tries+1]);
 }@catch(NSException *e){}@finally{BF18RelayoutBusy=NO;}
}
static void (*BF18ListLayout0)(id,SEL);
static void BF18ListLayout(id self,SEL sel){
 BF18ListLayout0(self,sel);
 @try{BF18PortraitRepair(self);}@catch(NSException *e){}
}
static void BF18PortraitTree(UIView *v,unsigned depth,unsigned *budget){
 if(!v||!*budget||depth>10)return;--*budget;
 if([v isKindOfClass:objc_getClass("SBIconListView")]){BF18PortraitRepair(v);return;}
 if([v isKindOfClass:objc_getClass("SBIconView")])return;
 for(UIView *child in v.subviews)BF18PortraitTree(child,depth+1,budget);
}
static void (*BFLayoutSubviews0)(id,SEL);
static void BFLiveLayout(id self,SEL sel){
 BFLayoutSubviews0(self,sel);
 if(object_getClass(self)==objc_getClass("SBFloatyFolderView")&&!BFExpandedFolderView(self)){
  unsigned restoreBudget=100;BF15GlassScan(self,CGSizeZero,NO,0,&restoreBudget);restoreBudget=100;BF16RestoreTree(self,0,&restoreBudget);
 }
 if(!BFEnabled()||object_getClass(self)!=objc_getClass("SBFloatyFolderView")||![(UIView*)self window]||
 object_getClass(DFGet(self,"folder"))!=BFOrdinaryFolder)return;
 @try{
  if(BFExpandedFolderView(self)){BFTraceView=self;NSUInteger fixBudget=100;BFFillExactChildren(self,BFDesiredSize(self),0,&fixBudget);unsigned portraitBudget=100;BF18PortraitTree(self,0,&portraitBudget);unsigned glassBudget=100;BF15GlassScan(self,BFDesiredSize(self),YES,0,&glassBudget);unsigned pageBudget=100;BF16SyncTree(self,0,&pageBudget);id f=DFGet(self,"folder");id name=DFGet(f,"displayName")?:DFGet(f,"name");NSUInteger titleBudget=100;BFTitleSmall(self,self,[name isKindOfClass:NSString.class]?name:nil,&titleBudget,0);}
  NSMutableString*r=[NSMutableString stringWithFormat:@"live folder bounds=%@",NSStringFromCGRect([(UIView*)self bounds])];
  NSUInteger b=180;BFCollectLive(self,0,&b,r);
  if(![r containsString:@"list visible="])return;
  BFLaunchFadePanel();
  NSString*old=objc_getAssociatedObject(self,BFObservedKey);
  if(![old isEqual:r]){objc_setAssociatedObject(self,BFObservedKey,[r copy],OBJC_ASSOCIATION_RETAIN_NONATOMIC);static unsigned n;if(n++<60)BFLog(r);}
 }@catch(NSException*e){}
}

// Trace the real native animator, not a second animation or a synthetic
// snapshot. No changes to the verified expanded icon layout or stock pivot rule.
static __weak id BFTraceAnimator;
static __weak id BFTraceFolder;
static __weak CALayer *BFTraceWrapper;
static unsigned BFTraceSerial,BFTraceAnimCount;
static BOOL BFTraceInPerform,BFTracePrepared;
static CFTimeInterval BFTracePreparedAt;
static NSString *BFTraceLayer(CALayer *l){
 if(!l)return @"nil";
 CATransform3D t=l.transform;
 return [NSString stringWithFormat:@"%@ b=%@ p=%@ a=%@ matrix=%.4f,%.4f,%.4f,%.4f,%.3f,%.3f opacity=%.3f hidden=%d",
 NSStringFromClass([l.delegate class]),NSStringFromCGRect(l.bounds),NSStringFromCGPoint(l.position),
 NSStringFromCGPoint(l.anchorPoint),t.m11,t.m12,t.m21,t.m22,t.m41,t.m42,l.opacity,l.hidden];
}
static NSString *BFTraceRect(UIView *v){
 if(!v||!v.window)return @"detached";
 CGRect model=[v convertRect:v.bounds toCoordinateSpace:v.window.screen.coordinateSpace];
 CALayer *layer=v.layer.presentationLayer,*window=v.window.layer.presentationLayer;
 CGRect pres=layer&&window?[layer convertRect:layer.bounds toLayer:window]:CGRectNull;
 return [NSString stringWithFormat:@"model=%@ presWindow=%@",NSStringFromCGRect(model),NSStringFromCGRect(pres)];
}
static UIView *BFTraceClip(UIView *root,unsigned depth,unsigned *budget){
 if(!root||depth>9||!*budget)return nil;--*budget;
 if(object_getClass(root)==objc_getClass("SBFloatyFolderBackgroundClipView"))return root;
 if([root isKindOfClass:objc_getClass("SBIconListView")])return nil;
 for(UIView *child in root.subviews){UIView *r=BFTraceClip(child,depth+1,budget);if(r)return r;}
 return nil;
}

// Use the same scoped native Reduce Motion/Cross-Fade mechanism as the
// existing Launchpad, with no change to the system preference. Only the
// Dock's native factory for the verified expanded ordinary folder enters.
static unsigned BFLaunchFadeDepth,BFLaunchFadeQueries;
static const void *BFLaunchAnimatorKey=&BFLaunchAnimatorKey;
static __weak id BFLaunchSelectedFolder;
static __weak CALayer *BFLaunchScaledLayer;
static BOOL BFLaunchNativeFade,BFLaunchOpening,BFLaunchScaleDone;
static CFTimeInterval BFLaunchSelectedAt;
static unsigned BFLaunchTurn;
static NSString *const BFLaunchScaleKey=@"msbd.bigfolder.launchpadScale";
static BOOL BFLaunchFadeQuery(void){
 if(!NSThread.isMainThread||!BFLaunchFadeDepth)return NO;
 BFLaunchFadeQueries++;return YES;
}
static BOOL BFLaunchFadeSelectBegin(id folder,BOOL animated){
 if(!animated||!BFLaunchFolderEligible(folder))return NO;
 BFLaunchFadeDepth++;BFLaunchFadeQueries=0;return YES;
}
static void BFLaunchFadeSelectEnd(id result,id folder,BOOL presenting,BOOL scope){
 if(!scope)return;
 if(BFLaunchFadeDepth)BFLaunchFadeDepth--;
 NSString *name=NSStringFromClass([result class]);
 if(result)objc_setAssociatedObject(result,BFLaunchAnimatorKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 BFLaunchSelectedFolder=folder;BFLaunchOpening=presenting;
 BFLaunchNativeFade=([[name lowercaseString] containsString:@"fade"]||[[name lowercaseString] containsString:@"cross"]);
 BFLaunchSelectedAt=CACurrentMediaTime();BFLaunchScaleDone=NO;++BFLaunchTurn;
 BFLog([NSString stringWithFormat:@"LAUNCH-SELECT side=%d open=%d native=%@ accessibilityQueries=%u nativeFade=%d",gDockSideApplied,presenting,name,BFLaunchFadeQueries,BFLaunchNativeFade]);
 // Record available folder-related animator classes once, outside the
 // animation transaction. Names only, no app content or user data.
 static BOOL listed;
 if(!listed){listed=YES;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
  unsigned n=0;Class *classes=objc_copyClassList(&n);
  NSMutableArray *matches=[NSMutableArray array];
  for(unsigned i=0;i<n&&matches.count<40;i++){
   NSString *c=NSStringFromClass(classes[i]),*lower=c.lowercaseString;
   if([lower containsString:@"folder"]&&([lower containsString:@"animator"]||[lower containsString:@"crossfade"]))[matches addObject:c];
  }
  free(classes);BFLog([NSString stringWithFormat:@"LAUNCH-CLASSES %@",[matches componentsJoinedByString:@" "]]);});
 }
 if(BFLaunchNativeFade)BFLaunchFadePanel();
}
static BOOL BFLaunchFadeAnimatorBegin(id animator){
 if(!NSThread.isMainThread)return NO;
 if(!objc_getAssociatedObject(animator,BFLaunchAnimatorKey)){
  UIView *v=DFSource(animator);if(!v)v=DFGet(animator,"_referenceFolderIconView");
  if(![v isKindOfClass:objc_getClass("SBIconView")])v=DFGet(animator,"targetIconView");
  if(![v isKindOfClass:objc_getClass("SBIconView")]||!v.window||v.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(v)||
      !BFLaunchFolderEligible(DFGet(DFGet(v,"icon"),"folder")))return NO;
 }
 BFLaunchFadeDepth++;BFLaunchFadeQueries=0;unsigned budget=100;BF16RestoreTree(BFTraceView,0,&budget);return YES;
}
static void BFLaunchFadeAnimatorEnd(id animator,BOOL scope){
 if(!scope)return;
 if(BFLaunchFadeDepth)BFLaunchFadeDepth--;
 BFLog([NSString stringWithFormat:@"LAUNCH-LIFECYCLE native=%@ accessibilityQueries=%u",NSStringFromClass([animator class]),BFLaunchFadeQueries]);
}
static void BFLaunchFadePanel(void){
 if(!BFLaunchNativeFade||BFLaunchScaleDone||CACurrentMediaTime()-BFLaunchSelectedAt>.4)return;
 UIView *v=BFTraceView;
 if(!BFExpandedFolderView(v)||DFGet(v,"folder")!=BFLaunchSelectedFolder||!v.window||v.window.screen!=UIScreen.mainScreen)return;
 unsigned budget=80;UIView *clip=BFTraceClip(v,0,&budget),*group=clip.superview;
 if(!clip||!group||!BFNewPanel(group.bounds.size,BFDesiredSize(v))||group==v||!CATransform3DIsIdentity(group.layer.transform))return;
 CALayer *layer=group.layer;
 for(NSString *key in layer.animationKeys){
  if([key isEqual:BFLaunchScaleKey])continue;
  id a=[layer animationForKey:key];
  if([a isKindOfClass:CAPropertyAnimation.class]&&[((CAPropertyAnimation*)a).keyPath hasPrefix:@"transform"])return;
 }
 // Same centered 105%→100%, 250ms curve as the verified Launchpad.
 int end=BFLaunchOpening?1:0;
 CGFloat fromScale=DMFadeScaleStart(end),toScale=DMFadeScaleEnd(end);
 CGRect b=layer.bounds;CGPoint a=layer.anchorPoint;
 DMFadePoint pivot={CGRectGetMidX(b),CGRectGetMidY(b)},anchor={b.origin.x+a.x*b.size.width,b.origin.y+a.y*b.size.height};
 DMFadePoint f=DMFadePivotOffset(fromScale,pivot,anchor),t=DMFadePivotOffset(toScale,pivot,anchor);
 CATransform3D start=CATransform3DMakeAffineTransform(CGAffineTransformMake(fromScale,0,0,fromScale,f.x,f.y)),
              finish=CATransform3DMakeAffineTransform(CGAffineTransformMake(toScale,0,0,toScale,t.x,t.y));
 if(BFLaunchScaledLayer&&BFLaunchScaledLayer!=layer)[BFLaunchScaledLayer removeAnimationForKey:BFLaunchScaleKey];
 if([layer animationForKey:BFLaunchScaleKey]&&layer.presentationLayer){
  CATransform3D p=layer.presentationLayer.transform;
  if(CATransform3DIsAffine(p)&&p.m11>=.98&&p.m11<=1.07&&fabs(p.m11-p.m22)<.001&&fabs(p.m12)<.001&&fabs(p.m21)<.001)start=p;
 }
 CABasicAnimation *z=[CABasicAnimation animationWithKeyPath:@"transform"];
 z.fromValue=[NSValue valueWithCATransform3D:start];z.toValue=[NSValue valueWithCATransform3D:finish];z.duration=.25;
 z.timingFunction=[CAMediaTimingFunction functionWithName:BFLaunchOpening?kCAMediaTimingFunctionEaseIn:kCAMediaTimingFunctionEaseOut];
 z.fillMode=kCAFillModeForwards;z.removedOnCompletion=NO;
 BFLaunchScaleDone=YES;BFLaunchScaledLayer=layer;
 [layer addAnimation:z forKey:BFLaunchScaleKey];
 unsigned serial=BFLaunchTurn;__weak CALayer *weak=layer;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,800*NSEC_PER_MSEC),dispatch_get_main_queue(),^{if(serial==BFLaunchTurn)[weak removeAnimationForKey:BFLaunchScaleKey];});
 BFLog([NSString stringWithFormat:@"LAUNCH-SCALE opening=%d class=%@ %.3f->%.3f",BFLaunchOpening,NSStringFromClass(group.class),start.m11,finish.m11]);
}

static void BFTraceSample(unsigned serial,int ms){
 if(serial!=BFTraceSerial||!BFTraceFolder)return;
 UIView *v=BFTraceView;
 if(DFGet(v,"folder")!=BFTraceFolder)v=nil;
 unsigned count=80;
 UIView *clip=BFTraceClip(v,0,&count);
 CALayer *l=BFTraceWrapper,*p=l.presentationLayer;
 BFLog([NSString stringWithFormat:@"zoom %u +%dms side=%d folder %@ clip %@ parent %@ wrapper %@ live %@",
 serial,ms,gDockSideApplied,BFTraceRect(v),BFTraceRect(clip),BFTraceRect(clip.superview),BFTraceLayer(l),BFTraceLayer(p)]);
}
static void BFZoomTraceBegin(id animator,BOOL closing,BOOL preparing){
 return; // B14: no delayed layer diagnostics
 if(!BFEnabled()||!BFConfigSeen||!NSThread.isMainThread||!gDockSideApplied||BFTraceSerial>=12)return;
 @try{
  UIView *source=DFSource(animator);
  if(!source)source=DFGet(animator,"_referenceFolderIconView");
  if(![source isKindOfClass:objc_getClass("SBIconView")])source=DFGet(animator,"targetIconView");
  id f=DFGet(DFGet(source,"icon"),"folder");
  if(object_getClass(f)!=BFOrdinaryFolder)return;
  BFGrid g=((BFGrid(*)(id,SEL))objc_msgSend)(f,sel_registerName("listGridSize"));
  if(g.columns!=BFCols||g.rows!=BFRows)return;
  BOOL reuse=!preparing&&BFTracePrepared&&BFTraceAnimator==animator&&BFTraceFolder==f&&CACurrentMediaTime()-BFTracePreparedAt<2;
  if(!reuse){BFTraceWrapper=nil;BFTraceAnimCount=0;++BFTraceSerial;}
  BFTraceFolder=f;BFTraceAnimator=animator;BFTraceInPerform=YES;
  BFTracePrepared=preparing;BFTracePreparedAt=CACurrentMediaTime();
  unsigned serial=BFTraceSerial;
  BFLog([NSString stringWithFormat:@"zoom %u %@ side=%d closing=%d source %@ sourceParent %@",
       serial,preparing?@"PREPARE":@"PERFORM",gDockSideApplied,closing,BFTraceRect(source),BFTraceRect(source.superview)]);
 }@catch(NSException *e){}
}
static void BFZoomTraceEnd(id animator,BOOL preparing){
 if(!BFTraceInPerform||animator!=BFTraceAnimator)return;
 BFTraceInPerform=NO;
 if(preparing)return;
 unsigned serial=BFTraceSerial;
 @try{BFTraceSample(serial,0);} @catch(NSException *e){}
 for(int msIndex=1;msIndex<=8;msIndex++){
  const int times[]={0,17,50,100,200,300,400,550,700};int ms=times[msIndex];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
   @try{BFTraceSample(serial,ms);}@catch(NSException *e){}
  });
 }
}
static void BFZoomTracePivot(CGPoint source,CGPoint raw,CGPoint wrong,CGPoint target,double scale,BOOL matched,BOOL redirected){
 if(!BFTraceInPerform)return;
 BFLog([NSString stringWithFormat:@"zoom %u pivot src=%@ raw=%@ priorTarget=%@ intended=%@ scale=%.6f matched=%d upright=%d",
 BFTraceSerial,NSStringFromCGPoint(source),NSStringFromCGPoint(raw),NSStringFromCGPoint(wrong),NSStringFromCGPoint(target),scale,matched,redirected]);
}
static void BFZoomTraceAnimation(CALayer *l,CAAnimation *a,NSString *key,BOOL corrected,BOOL before){
 if(!BFTraceInPerform||!l||!a||BFTraceAnimCount>=45)return;
 @try{
  id d=l.delegate;Class wrapper=objc_getClass("SBFTouchPassThroughView");
  BOOL isWrapper=wrapper&&[d isKindOfClass:wrapper];
  if(!isWrapper)return;
  if(before&&[a isKindOfClass:CAPropertyAnimation.class]){
   NSString *kp=((CAPropertyAnimation*)a).keyPath;
   if([kp hasPrefix:@"transform.scale"]||[kp hasPrefix:@"position"]||[kp hasPrefix:@"bounds"]||[kp hasPrefix:@"transform"])BFTraceWrapper=l;
  }
  if(!before&&!corrected)return;
  ++BFTraceAnimCount;
  NSString *values=@"";
  if([a isKindOfClass:CABasicAnimation.class]){
   CABasicAnimation *b=(CABasicAnimation*)a;
   values=[NSString stringWithFormat:@" kp=%@ additive=%d from=%@ to=%@ by=%@",b.keyPath,b.additive,b.fromValue,b.toValue,b.byValue];
  }else if([a isKindOfClass:CAPropertyAnimation.class])values=[NSString stringWithFormat:@" kp=%@",((CAPropertyAnimation*)a).keyPath];
  BFLog([NSString stringWithFormat:@"zoom %u anim %@ fixed=%d key=%@ class=%@ dur=%.5f%@ layer %@ super %@",
 BFTraceSerial,before?@"before":@"after",corrected,key,NSStringFromClass(a.class),a.duration,values,BFTraceLayer(l),BFTraceLayer(l.superlayer)]);
 }@catch(NSException *e){}
}


// B21: admit a blank content tap to Apple's EXISTING tap-to-close
// recognizer. Never create a second gesture or call a close selector.
// Native gesture arbitration, pan, drag, editing and animation stay native.
static BOOL BF21BoolGetter(id obj,const char *name){
 Class c=object_getClass(obj);
 if(!BFMethod(c,name,"B",2,NULL)&&!BFMethod(c,name,"c",2,NULL))return NO;
 return ((BOOL(*)(id,SEL))objc_msgSend)(obj,sel_registerName(name));
}
static BOOL BF21GapTouch(UIView *root,UIGestureRecognizer *gesture,UITouch *touch){
 if(!NSThread.isMainThread||!BFExpandedFolderView(root)||!root.window||
    root.window.screen!=UIScreen.mainScreen||!gTweakOn||BFLaunchFadeDepth||
    ![gesture isKindOfClass:UITapGestureRecognizer.class]||![touch isKindOfClass:UITouch.class]||
    touch.window!=root.window||!root.userInteractionEnabled||root.hidden)return NO;
 UITapGestureRecognizer *tap=(UITapGestureRecognizer*)gesture;
 if(tap.numberOfTapsRequired!=1||tap.numberOfTouchesRequired!=1||
    (tap.view!=root&&![tap.view isDescendantOfView:root]))return NO;
 if(BF21BoolGetter(root,"isEditing")||BF21BoolGetter(root,"isAnimatingRotation")||
    BF21BoolGetter(root,"isConvertingIconListStyle"))return NO;
 UIView *hit=touch.view;
 if(!hit||hit.window!=root.window||![hit isDescendantOfView:root])return NO;
 BOOL protectedHit=NO,content=NO,moving=NO,editing=NO,reached=NO;
 UIView *clip=nil;CGSize target=BFDesiredSize(root);
 Class iconClass=objc_getClass("SBIconView"),listClass=objc_getClass("SBIconListView");
 for(unsigned i=0;hit&&i<20;i++,hit=hit.superview){
  if(hit==root){reached=YES;break;}
  NSString *name=NSStringFromClass(hit.class);
  if([hit isKindOfClass:iconClass]||[hit isKindOfClass:UIControl.class]||
     [hit isKindOfClass:UITextView.class]||[name containsString:@"IconView"]||
     [name containsString:@"IconImage"]||[name containsString:@"IconLabel"]||
     [name containsString:@"PageControl"]||[name containsString:@"Title"]){
    protectedHit=YES;break;
  }
  if([hit isKindOfClass:listClass]){
   if(![DFGet(hit,"iconLocation") isEqual:BFLocation()])return NO;
   content=YES;editing|=BF21BoolGetter(hit,"isEditing");
  }
  if(object_getClass(hit)==objc_getClass("SBFloatyFolderScrollView")){
   UIScrollView *sv=(UIScrollView*)hit;content=YES;
   moving|=sv.isDragging||sv.isDecelerating;
  }
  if(object_getClass(hit)==objc_getClass("SBFloatyFolderBackgroundClipView")){
   clip=hit;content=YES;
  }
 }
 // Clip may be the touch-view itself; require a genuinely expanded
 // native clip, not a title, miniature, or a temporarily reused view.
 if(!clip||!reached||!BFNewPanel(clip.bounds.size,target)||
    !CGRectContainsPoint(clip.bounds,[touch locationInView:clip]))return NO;
 return BF21GapAdmission(NO,YES,content,protectedHit,moving,editing);
}
static BOOL (*BF21Tap0)(id,SEL,id,id);
static BOOL BF21Tap(id self,SEL sel,id gesture,id touch){
 BOOL native=BF21Tap0(self,sel,gesture,touch);if(native)return YES;
 @try{
  if(BF21GapTouch(self,gesture,touch)){
   static unsigned n;if(n++<20)BFLog(@"GAP21 native close tap admitted");return YES;
  }
 }@catch(NSException *e){}
 return NO;
}
// Older/newer native implementations may inline the dedicated qualifier
// into the standard delegate. Use that fallback only for the exact native
// _tapGesture object, never other recognizers or general UIKit methods.
static BOOL (*BF21TapDelegate0)(id,SEL,id,id);
static BOOL BF21TapDelegate(id self,SEL sel,id gesture,id touch){
 BOOL native=BF21TapDelegate0(self,sel,gesture,touch);if(native)return YES;
 @try{
  if(object_getClass(self)!=objc_getClass("SBFloatyFolderView"))return NO;
  Ivar iv=class_getInstanceVariable(object_getClass(self),"_tapGesture");
  const char *type=iv?ivar_getTypeEncoding(iv):NULL;
  if(iv&&type&&type[0]=='@'&&object_getIvar(self,iv)==gesture&&BF21GapTouch(self,gesture,touch)){
    static unsigned n;if(n++<20)BFLog(@"GAP21 native delegate close tap admitted");return YES;
  }
 }@catch(NSException *e){}
 return NO;
}
static BOOL BF21TapABI(Class cls,const char *name){
 if(!BFMethod(cls,name,"B",4,"@")&&!BFMethod(cls,name,"c",4,"@"))return NO;
 Method m=class_getInstanceMethod(cls,sel_registerName(name));
 char arg[16]={0};method_getArgumentType(m,3,arg,sizeof arg);return !strcmp(arg,"@");
}
static void BF21InstallTap(Class view){
 const char *specific="_tapToCloseGestureRecognizer:shouldReceiveTouch:";
 if(BF21TapABI(view,specific)){
   MSHookMessageEx(view,sel_registerName(specific),(IMP)BF21Tap,(IMP*)&BF21Tap0);
   BFLog(@"GAP21 native tap qualifier installed");return;
 }
 const char *general="gestureRecognizer:shouldReceiveTouch:";
 Ivar iv=class_getInstanceVariable(view,"_tapGesture");
 if(iv&&ivar_getTypeEncoding(iv)&&ivar_getTypeEncoding(iv)[0]=='@'&&BF21TapABI(view,general)){
   MSHookMessageEx(view,sel_registerName(general),(IMP)BF21TapDelegate,(IMP*)&BF21TapDelegate0);
   BFLog(@"GAP21 native delegate fallback installed");return;
 }
 BFLog(@"GAP21 native tap ABI unavailable; unchanged");
}
static void BFInstall(void){
 if(!BFDevice())return;
 Class provider=objc_getClass("SBHDefaultIconListLayoutProvider"),mgr=objc_getClass("SBHIconManager"),
       model=objc_getClass("SBHIconModel"),folder=objc_getClass("SBFolder"),
       view=objc_getClass("SBFloatyFolderView"),config=objc_getClass("SBIconListGridLayoutConfiguration");
 const char*cs="layoutForIconLocation:";
 const char*gs="listGridSizeForFolderClass:";
 Method m=provider?class_getInstanceMethod(provider,sel_registerName(cs)):NULL;
 // Verify every required ABI BEFORE installing any hook.
 BOOL ok=m&&BFMethod(provider,cs,"@",3,"@")&&BFMethod(mgr,"listLayoutProvider","@",2,NULL)&&BFMethod(object_getClass(view),"defaultIconLocation","@",2,NULL)&&
 BFGridMethod(mgr,gs,YES)&&BFGridMethod(model,gs,YES)&&BFGridMethod(folder,"listGridSize",NO)&&
 BFMethod(view,"_iconListViewSize","{CGSize=dd}",2,NULL)&&BFMethod(view,"folder","@",2,NULL)&&
 BFMethod(config,"listSizeForIconSpacingCalculation","{CGSize=dd}",2,NULL)&&
 BFMethod(view,"_frameForScalingView","{CGRect={CGPoint=dd}{CGSize=dd}}",2,NULL)&&
 BFMethod(view,"_pageWidth","d",2,NULL);
 const char*gets[]={"numberOfPortraitColumns","numberOfPortraitRows","numberOfLandscapeColumns","numberOfLandscapeRows"};
 const char*sets[]={"setNumberOfPortraitColumns:","setNumberOfPortraitRows:","setNumberOfLandscapeColumns:","setNumberOfLandscapeRows:"};
 for(int i=0;i<4;i++)ok=ok&&BFMethod(config,gets[i],"Q",2,NULL)&&BFMethod(config,sets[i],"v",3,"Q");
 if(!ok){BFLog(@"BigFolder21 native ABI unavailable: no changes");return;}
 // Read the Dock master preference once; grid models cannot be toggled live.
 CFPropertyListRef pref=DMCopyPref(CFSTR("tweakEnabled"));
 BOOL enabled=!pref||CFGetTypeID(pref)!=CFBooleanGetTypeID()||CFBooleanGetValue((CFBooleanRef)pref);
 if(pref)CFRelease(pref);if(!enabled){BFLog(@"BigFolder21 disabled at respring");return;}
 BFOrdinaryFolder=folder;BFConfigClass=config;
 MSHookMessageEx(provider,sel_registerName(cs),(IMP)BFLayout,(IMP*)&BFLayout0);
 MSHookMessageEx(config,sel_registerName("listSizeForIconSpacingCalculation"),(IMP)BFSpacing,(IMP*)&BFSpacing0);
 MSHookMessageEx(mgr,sel_registerName(gs),(IMP)BFManagerGrid,(IMP*)&BFManager0);
 MSHookMessageEx(model,sel_registerName(gs),(IMP)BFModelGrid,(IMP*)&BFModel0);
 MSHookMessageEx(view,sel_registerName("_iconListViewSize"),(IMP)BFViewSize,(IMP*)&BFViewSize0);
 MSHookMessageEx(view,sel_registerName("_frameForScalingView"),(IMP)BFScalingFrame,(IMP*)&BFScaling0);
 MSHookMessageEx(view,sel_registerName("_pageWidth"),(IMP)BFPageWidth,(IMP*)&BFPageWidth0);
 const char*rshape="{CGRect={CGPoint=dd}{CGSize=dd}}";
 if(BFMethod(view,"_pageBackgroundFrameForPageRect:",rshape,3,rshape))MSHookMessageEx(view,sel_registerName("_pageBackgroundFrameForPageRect:"),(IMP)BFBackgroundFrame,(IMP*)&BFBackground0);
 else BFLog(@"background page frame ABI unavailable");
 Method listFrame=class_getInstanceMethod(view,sel_registerName("_iconListFrameForPageRect:atIndex:"));
 char idx[16]={0};if(listFrame)method_getArgumentType(listFrame,3,idx,sizeof idx);
 if(BFMethod(view,"_iconListFrameForPageRect:atIndex:",rshape,4,rshape)&&!strcmp(idx,"Q"))MSHookMessageEx(view,sel_registerName("_iconListFrameForPageRect:atIndex:"),(IMP)BFListFrame,(IMP*)&BFListFrame0);
 else BFLog(@"icon list page frame ABI unavailable");
 if(BFMethod(view,"layoutSubviews","v",2,NULL))MSHookMessageEx(view,sel_registerName("layoutSubviews"),(IMP)BFLiveLayout,(IMP*)&BFLayoutSubviews0);
 Class scroll=objc_getClass("SBFloatyFolderScrollView");
 if(BFMethod(scroll,"layoutSubviews","v",2,NULL))MSHookMessageEx(scroll,sel_registerName("layoutSubviews"),(IMP)BF16ScrollLayout,(IMP*)&BF16ScrollLayout0);
 else BFLog(@"page scroll layout ABI unavailable");
 
 Class glass=objc_getClass("SBFolderBackgroundView"),clip=objc_getClass("SBFloatyFolderBackgroundClipView"),list=objc_getClass("SBIconListView");
 if(BFMethod(glass,"layoutSubviews","v",2,NULL))MSHookMessageEx(glass,sel_registerName("layoutSubviews"),(IMP)BF18GlassLayout,(IMP*)&BF18GlassLayout0);
 if(BFMethod(glass,"didMoveToSuperview","v",2,NULL))MSHookMessageEx(glass,sel_registerName("didMoveToSuperview"),(IMP)BF18GlassMove,(IMP*)&BF18GlassMove0);
 if(BFMethod(glass,"setHidden:","v",3,"B"))MSHookMessageEx(glass,sel_registerName("setHidden:"),(IMP)BF18GlassHidden,(IMP*)&BF18GlassHidden0);
 if(BFMethod(clip,"layoutSubviews","v",2,NULL))MSHookMessageEx(clip,sel_registerName("layoutSubviews"),(IMP)BF18ClipLayout,(IMP*)&BF18ClipLayout0);
 if(BFMethod(list,"layoutOrientation","q",2,NULL))MSHookMessageEx(list,sel_registerName("layoutOrientation"),(IMP)BF18LayoutOrientation,(IMP*)&BF18LayoutOrientation0);
 if(BFMethod(list,"layoutSubviews","v",2,NULL))MSHookMessageEx(list,sel_registerName("layoutSubviews"),(IMP)BF18ListLayout,(IMP*)&BF18ListLayout0);
 BOOL co=BF19CoordABI(list,"iconCoordinateForIndex:forOrientation:",4,"Q","q",YES);
 BOOL ci=BF19CoordABI(list,"coordinateForIconAtIndex:",3,"Q",NULL,YES);
 BOOL ck=BF19CoordABI(list,"coordinateForIcon:",3,"@",NULL,YES);
 BOOL inv=BF19CoordABI(list,"indexForCoordinate:forOrientation:",4,NULL,"q",NO);
 if(co)MSHookMessageEx(list,sel_registerName("iconCoordinateForIndex:forOrientation:"),(IMP)BF19CoordOrient,(IMP*)&BF19CoordOrient0);
 if(ci)MSHookMessageEx(list,sel_registerName("coordinateForIconAtIndex:"),(IMP)BF19CoordIndex,(IMP*)&BF19CoordIndex0);
 if(ck)MSHookMessageEx(list,sel_registerName("coordinateForIcon:"),(IMP)BF19CoordIcon,(IMP*)&BF19CoordIcon0);
 if(inv)MSHookMessageEx(list,sel_registerName("indexForCoordinate:forOrientation:"),(IMP)BF19IndexOrient,(IMP*)&BF19IndexOrient0);
 BFLog([NSString stringWithFormat:@"PORTRAIT19 hooks orient=%d index=%d icon=%d inverse=%d",co,ci,ck,inv]);
 BF21InstallTap(view);
 BFInstalled=YES;BFLog(@"BigFolder21 installed: native portrait 6x8, landscape 8x6, panel and page sizing; rectangular pivot; launch tile/native fade");
}

#include "DMBigFolderDirectFade.h"

#include "DMBigFolderResearch.h"
