#pragma once
#include <math.h>
#include <stdbool.h>
// Screen-space only. Native side target was captured before the Dock revealed.
// The Log's mirrored sides both had the same omitted along-Dock component.
typedef struct { double x,y; } DHPoint;
static inline bool DHInsideSide(DHPoint p,int side,double width,double height,double maxInset) {
    if(!isfinite(p.x)||!isfinite(p.y)||p.y<0||p.y>height)return false;
    double inset=side==1?p.x:width-p.x;
    return inset>0&&inset<=maxInset;
}
static inline bool DHCorrectTarget(DHPoint raw,DHPoint icon,int side,double width,double height,
    double iconSize,double dockEdgeX,double visibleRoom,DHPoint *out,int *mode) {
    if(!out||!mode||!isfinite(raw.x)||!isfinite(raw.y)||!isfinite(icon.x)||!isfinite(icon.y)||
       !isfinite(width)||!isfinite(height)||!isfinite(iconSize)||width<=0||height<=0||iconSize<=0||(side!=1&&side!=2))return false;
    double edge=side==1?0:width,dir=side==1?1:-1;
    // Never change an already visible native frame, bottom Dock, or unrelated view.
    if(dir*(raw.x-edge)>=0)return false;
    double maxTravel=3*iconSize,room=isfinite(visibleRoom)&&visibleRoom>0?visibleRoom:2*iconSize;
    double along=icon.y-raw.y;
    if(along<=1||along>maxTravel)return false;
    DHPoint target;
    // If UIKit already moved the matching icon to its final model position
    // when the old native rectangle was queried, use the actual visible center.
    if(DHInsideSide(icon,side,width,height,room)){
        if(fabs(dir*(icon.x-raw.x)-along)>1.5)return false;
        target=icon;*mode=1;
    }else {
        // Same matching icon must still be at the native outside coordinate.
        if(dir*(icon.x-edge)>=0||fabs(raw.x-icon.x)>1.5)return false;
        // Dock view's bottom edge at rest maps to the screen's side edge.
        // The native along-axis error independently measures its travel.
        double inward=dir*(edge-dockEdgeX);
        if(isfinite(inward)&&inward>0&&fabs(inward-along)<=1.5){
            target=(DHPoint){icon.x+dir*inward,icon.y};*mode=2;
        }else{
            // Some releases hide via a child of the full-size Dock view.
            // Verified icon identity + equal cross-axis travel, not a fixed offset.
            target=(DHPoint){icon.x+dir*along,icon.y};*mode=3;
        }
        if(!DHInsideSide(target,side,width,height,room))return false;
    }
    *out=target;return true;
}
