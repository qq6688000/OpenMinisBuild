#pragma once
#include <math.h>
#include <stdbool.h>
typedef struct { double x,y; } DFPoint;
static inline DFPoint DFZoomPoint(DFPoint source,DFPoint pivot,double scale) {
    return (DFPoint){pivot.x+scale*(source.x-pivot.x),pivot.y+scale*(source.y-pivot.y)};
}
static inline bool DFCorrectPivot(DFPoint source,DFPoint raw,DFPoint expectedScreen,DFPoint actualLocal,double scale,DFPoint *out) {
    if (!out||!isfinite(scale)||scale<2||scale>50||!isfinite(source.x)||!isfinite(source.y)||!isfinite(raw.x)||!isfinite(raw.y)||
        !isfinite(expectedScreen.x)||!isfinite(expectedScreen.y)||!isfinite(actualLocal.x)||!isfinite(actualLocal.y)) return false;
    DFPoint derived=DFZoomPoint(source,raw,scale);
    // Only the evidenced bug: the unconverted screen target used in the turned view.
    if (hypot(derived.x-expectedScreen.x,derived.y-expectedScreen.y)>3 || hypot(derived.x-actualLocal.x,derived.y-actualLocal.y)<3) return false;
    *out=(DFPoint){source.x+(source.x-actualLocal.x)/(scale-1),source.y+(source.y-actualLocal.y)/(scale-1)};
    return true;
}

// A native pivot encodes the miniature's position before the Dock moves.
// Decode it without reading the later model-layer position.
static inline DFPoint DFNativeSource(DFPoint raw,DFPoint wrong,double scale) {
    return (DFPoint){(wrong.x+(scale-1)*raw.x)/scale,(wrong.y+(scale-1)*raw.y)/scale};
}
static inline bool DFNear(DFPoint a,DFPoint b,double eps) {
    return isfinite(a.x)&&isfinite(a.y)&&isfinite(b.x)&&isfinite(b.y)&&hypot(a.x-b.x,a.y-b.y)<=eps;
}
static inline bool DFSideTravel(DFPoint a,DFPoint b,double maxTravel) {
    return isfinite(a.x)&&isfinite(a.y)&&isfinite(b.x)&&isfinite(b.y)&&fabs(a.y-b.y)<=1.0&&fabs(a.x-b.x)<=maxTravel;
}
static inline bool DFVisibleSide(DFPoint a,int side,double width,double maxTravel) {
    return isfinite(a.x)&&isfinite(a.y)&&a.x>=0&&a.x<=width&&
        (side==1?a.x<=maxTravel:side==2&&width-a.x<=maxTravel);
}
static inline bool DFCorrectMovingPivot(DFPoint model,DFPoint presentation,DFPoint tap,DFPoint raw,
    DFPoint wrong,DFPoint center,double scale,int side,double width,double maxTravel,bool closing,
    DFPoint *nativeOut,DFPoint *landingOut,DFPoint *pivotOut) {
    if(!nativeOut||!landingOut||!pivotOut||!isfinite(scale)||scale<2||scale>50||
       !isfinite(width)||width<=0||!isfinite(maxTravel)||maxTravel<=0||
       !isfinite(raw.x)||!isfinite(raw.y)||!isfinite(wrong.x)||!isfinite(wrong.y)||
       !isfinite(center.x)||!isfinite(center.y)||hypot(wrong.x-center.x,wrong.y-center.y)<3||
       (side!=1&&side!=2))return false;
    DFPoint native=DFNativeSource(raw,wrong,scale);
    bool visibleTap=DFVisibleSide(tap,side,width,maxTravel)&&DFSideTravel(native,tap,maxTravel);
    bool matched=DFNear(native,model,.3)||DFNear(native,presentation,.3)||DFNear(native,tap,.3);
    // The only relaxed case is a validated horizontal Dock slide, never
    // an arbitrary pivot or a vertical/other animator correction.
    if(!matched && !(visibleTap && (DFSideTravel(native,model,maxTravel)||DFSideTravel(native,presentation,maxTravel))))return false;
    if(side==1?(native.x< -maxTravel||native.x>maxTravel):(native.x<width-maxTravel||native.x>width+maxTravel))return false;
    DFPoint landing=native;
    // At close native's miniature may be outside the screen while the real
    // dock slides back. Align that exact miniature with the recorded visible slot.
    if(closing && visibleTap && (side==1?native.x<0:native.x>width))landing=tap;
    *nativeOut=native;*landingOut=landing;
    *pivotOut=(DFPoint){landing.x+(landing.x-center.x)/(scale-1),landing.y+(landing.y-center.y)/(scale-1)};
    return true;
}
