#pragma once
#include "DMLibrarySideXY.h"
// Outward local direction. Main icon stays upright and centered.
static inline DMLibraryXY DMLibraryStackVector(int side,double d) {
    if (side<0 || side>2 || !isfinite(d) || d<0) return (DMLibraryXY){NAN,NAN};
    if (side==0) return (DMLibraryXY){0,-d};
    return (DMLibraryXY){side==1?-d:d,0};
}
// The observed native source vectors are cardinal, sometimes already rotated
// by the host. Keep their magnitude and normalize only the three backed pods.
static inline DMLibraryXY DMLibraryStackTarget(int side,unsigned long long index,DMLibraryXY anchor,DMLibraryXY raw,double tol) {
    DMLibraryXY bad={NAN,NAN};
    if ((side!=0 && side!=2) || index<1 || index>3 ||
        !isfinite(anchor.x)||!isfinite(anchor.y)||!isfinite(raw.x)||!isfinite(raw.y)||!isfinite(tol)||tol<=0) return bad;
    double x=raw.x-anchor.x,y=raw.y-anchor.y,d=hypot(x,y);
    if (d>tol || d<.01 || fmin(fabs(x),fabs(y))>fmax(.35,d*.10)) return bad;
    DMLibraryXY v=DMLibraryStackVector(side,d);
    return (DMLibraryXY){anchor.x+v.x,anchor.y+v.y};
}

// In the far-end bottom layout native match-move already returns the
// foreground group to the real icon. Retain both native match axes and
// adjust only the relative backed-pod shape in the hidden source frame.
static inline int DMLibraryBottomTailSafe(double width,double height,DMLibraryXY model,DMLibraryXY live,double tol) {
    return isfinite(width)&&isfinite(height)&&width>0&&height>0&&
      isfinite(model.x)&&isfinite(model.y)&&isfinite(live.x)&&isfinite(live.y)&&isfinite(tol)&&tol>0&&
      model.x>0&&model.x<width&&model.y>height*.75&&model.y<height&&
      live.x>0&&live.x<width*1.1&&live.y>height&&live.y<height*1.3&&
      fabs(live.x-model.x)<=tol&&fabs(live.y-model.y)<=height*.25;
}
