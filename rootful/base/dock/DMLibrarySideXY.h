#pragma once
#include <math.h>
typedef struct { double x,y; } DMLibraryXY;
static inline DMLibraryXY DMLibrarySideSourceDelta(int side,double width,double height,DMLibraryXY model,DMLibraryXY live,DMLibraryXY source,double tol) {
    DMLibraryXY zero={0,0};
    if ((side!=1 && side!=2) || !isfinite(width)||!isfinite(height)||width<=0||height<=0||
        !isfinite(model.x)||!isfinite(model.y)||!isfinite(live.x)||!isfinite(live.y)||!isfinite(source.x)||!isfinite(source.y)||
        !isfinite(tol)||tol<=0 || model.x<0 || model.x>width || model.y<=0 || model.y>=height ||
        (side==1 && model.x>width*.25) || (side==2 && model.x<width*.75) ||
        fabs(live.x-model.x)>width*.35 || live.y-model.y<height*.05 ||
        live.y>height*1.2 || fabs(source.x-live.x)>tol || fabs(source.y-live.y)>tol) return zero;
    DMLibraryXY delta={model.x-live.x,model.y-live.y};
    return delta;
}
// The far-end slot has little Y separation from the hidden native slot.
// Require the actual side's offscreen X, finite geometry, and proximity to
// the hidden source; keep the proven beside-Finder branch unchanged.
static inline DMLibraryXY DMLibrarySideDeltaForLayout(int side,int beside,double width,double height,DMLibraryXY model,DMLibraryXY live,DMLibraryXY source,double tol) {
    DMLibraryXY d=DMLibrarySideSourceDelta(side,width,height,model,live,source,tol);
    if (beside || d.x!=0 || d.y!=0) return d;
    DMLibraryXY zero={0,0};
    if ((side!=1 && side!=2) || !isfinite(width)||!isfinite(height)||width<=0||height<=0||
        !isfinite(model.x)||!isfinite(model.y)||!isfinite(live.x)||!isfinite(live.y)||
        !isfinite(source.x)||!isfinite(source.y)||!isfinite(tol)||tol<=0||
        model.x<0||model.x>width||model.y<=0||model.y>=height||
        (side==1 && (model.x>width*.25 || live.x>=0))||
        (side==2 && (model.x<width*.75 || live.x<=width))||
        fabs(live.x-model.x)<2. || fabs(live.x-model.x)>width*.35||
        fabs(live.y-model.y)>tol || live.y<0 || live.y>height*1.2||
        fabs(source.x-live.x)>tol || fabs(source.y-live.y)>tol) return zero;
    return (DMLibraryXY){model.x-live.x,model.y-live.y};
}
static inline DMLibraryXY DMLibrarySideWrapperUndo(double width,double height,DMLibraryXY model,DMLibraryXY live,int owned) {
    DMLibraryXY zero={0,0};
    if(!isfinite(width)||!isfinite(height)||width<=0||height<=0||!isfinite(model.x)||!isfinite(model.y)||!isfinite(live.x)||!isfinite(live.y)) return zero;
    double dx=live.x-model.x,dy=live.y-model.y;
    if (hypot(dx,dy)>1.35*hypot(width,height) || (!owned && hypot(dx,dy)<2.)) return zero;
    DMLibraryXY d={-dx,-dy};
    return d;
}
