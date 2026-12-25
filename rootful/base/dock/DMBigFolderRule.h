#pragma once
#include <math.h>
typedef struct { double width,height; } BFSize;
enum { BFCols=6, BFRows=8, BFLandscapeCols=8, BFLandscapeRows=6, BFCapacity=48 };
static inline BFSize BFPanelBase(double width,double height){
    if(!isfinite(width)||!isfinite(height)||width<700||height<700)return (BFSize){0,0};
    // Leave native title and page indicator space, side margins for outside-tap.
    double w=width-(width>height?92.:64.);
    double h=fmin(height-168.,width>height?620.:880.);
    if(w<680||h<520)return (BFSize){0,0};
    return (BFSize){floor(w),floor(h)};
}
// B16 measured landscape centers in local points: first y=75,
// last y=504, step 107.25. Keep these end insets and add another
// complete native row step rather than squeeze any of the six rows.
static inline double BFRowPitch(BFSize base){return (base.height-171.)/4.;}
static inline BFSize BFPanel(double width,double height){
 BFSize base=BFPanelBase(width,height);
 if(width>height&&base.width>0){
  double extra=BFRowPitch(base);
  base.height=fmin(base.height+extra,height-60.);
 }
 return base;
}

// Native 0/0 landscape pair is distinct from an invalid mixed zero. Keep
// this representation unchanged; do not invent separate landscape defaults.
static inline int BFStockGridSupported(unsigned pc,unsigned pr,unsigned lc,unsigned lr){
 return ((pc==4&&pr==4)||(pc==3&&pr==3))&&((lc==0&&lr==0)||(lc==4&&lr==4));
}
// Accept only the exact previous private branch grid on upgrade, never
// arbitrary custom layouts or mixed-zero landscape values.
static inline int BFPreviousGrid(unsigned pc,unsigned pr,unsigned lc,unsigned lr){
 return pc==5&&pr==8&&((lc==0&&lr==0)||(lc==8&&lr==5));
}
static inline int BFExpandedGrid(unsigned pc,unsigned pr,unsigned lc,unsigned lr){
 return pc==BFCols&&pr==BFRows&&((lc==0&&lr==0)||(lc==BFLandscapeCols&&lr==BFLandscapeRows));
}


// A live verified folder owns its decoration even while the native
// resize temporarily reports the other orientation's dimensions.
// Detached native zoom wrapper retains the original exact-size fallback.
enum { BFGlassKeep, BFGlassHide, BFGlassRestore };
static inline int BFGlassAction(int parent,int iconContent,int rootKnown,int expanded,int animatorExact,int owned){
 if(!parent||iconContent)return owned?BFGlassRestore:BFGlassKeep;
 if(rootKnown)return expanded?BFGlassHide:(owned?BFGlassRestore:BFGlassKeep);
 if(animatorExact)return BFGlassHide;
 return BFGlassKeep;
}
static inline int BFPortraitOrientation(int original,int verified,int root){
 return verified&&(root==1||root==2)&&(original==3||original==4)?root:original;
}
static inline int BFPortraitRelayout(int verified,unsigned cols,unsigned rows,int overlap,unsigned tries){
 return verified&&tries<2&&((cols==8&&rows==6)||overlap);
}
static inline double BFTitleY(double midpoint,double baselineHeight){
 return fmax(34.,midpoint-baselineHeight*.5-38.);
}

// B21 title: portrait only; horizontal B20 position is exactly unchanged.
static inline double BF21TitleY(double midpoint,double baselineHeight,double width,double height){
 return BFTitleY(midpoint,baselineHeight)+(width<height?30.:0.);
}
// Native admission always wins. Extend just the verified empty folder
// content surface; never admit a protected icon/control or moving page.
static inline int BF21GapAdmission(int native,int verified,int content,int protectedHit,int moving,int editing){
 return native||(verified&&content&&!protectedHit&&!moving&&!editing);
}

// Fix only the exact stale eight-column mapping observed on portrait.
// Do not invent coordinates for gaps, other custom layouts or invalid indexes.
typedef struct { long long row,col; } BF19Coord;
static inline BF19Coord BF19PortraitCoord(BF19Coord raw,unsigned long long index,int verified,int *changed){
 if(changed)*changed=0;
 if(!verified||index>=48||raw.row!=(long long)(index/8+1)||raw.col!=(long long)(index%8+1))return raw;
 BF19Coord target={(long long)(index/6+1),(long long)(index%6+1)};
 if(changed)*changed=(raw.row!=target.row||raw.col!=target.col);
 return target;
}
static inline unsigned long long BF19PortraitIndex(unsigned long long raw,BF19Coord c,int verified){
 if(!verified||c.row<1||c.row>8||c.col<1||c.col>6)return raw;
 unsigned long long stale=(unsigned long long)(c.row-1)*8+c.col-1;
 if(raw!=stale)return raw;
 return (unsigned long long)(c.row-1)*6+c.col-1;
}

// Center the expanded panel itself on both screen axes.
typedef struct { double x,y,w,h; } BFRect;
static inline BFRect BFOuterRect(BFRect stock,BFRect screen,BFSize target){
 (void)stock;
 double x=screen.x+(screen.w-target.width)*.5;
 double y=screen.y+(screen.h-target.height)*.5;
 return (BFRect){x,y,target.width,target.height};
}


// The folder's animation is a native anisotropic zoom. An upright
// landscape wrapper must decode the actual miniature using both scales;
// the old square-folder rule incorrectly used sx for both axes.
#include "DMFolderGeometry.h"
static inline bool BFRectZoomPivot(DFPoint model,DFPoint presentation,DFPoint tap,DFPoint raw,
    DFPoint wrong,DFPoint center,double sx,double sy,int side,double width,double travel,bool closing,
    DFPoint *nativeOut,DFPoint *landingOut,DFPoint *pivotOut){
 if(!nativeOut||!landingOut||!pivotOut||!isfinite(sx)||!isfinite(sy)||sx<2||sx>50||sy<2||sy>50||
    !isfinite(width)||width<=0||!isfinite(travel)||travel<=0||(side!=1&&side!=2)||
    !isfinite(raw.x)||!isfinite(raw.y)||!isfinite(wrong.x)||!isfinite(wrong.y)||
    !isfinite(center.x)||!isfinite(center.y)||hypot(wrong.x-center.x,wrong.y-center.y)<3)return false;
 DFPoint n={(wrong.x+(sx-1)*raw.x)/sx,(wrong.y+(sy-1)*raw.y)/sy};
 // Unlike the earlier isotropic fallback, the real miniature is encoded
 // precisely by both axes. Require an exact observed endpoint (<=0.35pt).
 if(!DFNear(n,model,.35)&&!DFNear(n,presentation,.35)&&!DFNear(n,tap,.35))return false;
 if(side==1?(n.x< -travel||n.x>travel):(n.x<width-travel||n.x>width+travel))return false;
 DFPoint visible=n;
 if(closing&&(side==1?n.x<0:n.x>width)){
  if(DFVisibleSide(tap,side,width,travel)&&DFSideTravel(n,tap,travel))visible=tap;
  else if(DFVisibleSide(model,side,width,travel)&&DFSideTravel(n,model,travel))visible=model;
  else if(DFVisibleSide(presentation,side,width,travel)&&DFSideTravel(n,presentation,travel))visible=presentation;
  else return false;
 }
 *nativeOut=n;*landingOut=visible;
 *pivotOut=(DFPoint){visible.x+(visible.x-center.x)/(sx-1),visible.y+(visible.y-center.y)/(sy-1)};
 return true;
}
