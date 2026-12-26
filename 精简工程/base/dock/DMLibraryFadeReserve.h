#pragma once
#include <math.h>
// Recover a missing native icon slot only while a launchpad modal fade owns
// this Dock. Native coordinate space remains the unsigned raw row.
typedef struct { double x,y,w,h,growth; int ok; } DMFadeReservation;
static inline DMFadeReservation DMFadeReserveSlot(double nativeX,double nativeY,double width,double height,double listsEnd,double platterWidth,double spacing,double side,double listY,double listH) {
    DMFadeReservation no={0,0,0,0,0,0};
    if(!isfinite(nativeX)||!isfinite(nativeY)||!isfinite(width)||!isfinite(height)||
        !isfinite(listsEnd)||!isfinite(platterWidth)||!isfinite(spacing)||!isfinite(side)||!isfinite(listY)||!isfinite(listH)||
        width>=1.||width<0.||side<8.||side>150.||listH<=side||listsEnd<=0||platterWidth<listsEnd-1.||spacing<0||spacing>side)return no;
    double after=platterWidth-listsEnd;
    if(after>side+spacing+2.)return no;
    // The stock absent-width rect normally marks the trailing slot; respect
    // that location when it agrees with the actual list geometry.
    double x=fabs(nativeX-listsEnd)<=spacing+1.?nativeX:listsEnd;
    double y=fabs(height-side)<1.&&fabs(nativeY-(listY+(listH-side)/2.))<=side*.25?nativeY:listY+(listH-side)/2.;
    double extra=fmax(side,side+spacing-fmax(0.,after));
    return (DMFadeReservation){x,y,side,side,extra,1};
}
