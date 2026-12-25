#pragma once
#include <stdbool.h>
#include <math.h>
// The native container can replace the Dock parent after a window opens.
// Authorize only a closing instance that exactly retains the last verified
// open geometry, not a new animation or an unrecognized source.
typedef struct {
 int side,lastSide;
 bool closing,sameFolder,priorOpen,sameBounds,nativeContainer,screenBasis,hasClip,identitySublayers;
 double x,y,ax,ay,oldX,oldY,oldAX,oldAY,cx,cy,oldCX,oldCY;
} BFSCFacts;
static inline bool BFSCNativeClose(BFSCFacts f) {
 if((f.side!=1&&f.side!=2)||f.side!=f.lastSide||!f.closing||!f.sameFolder||
    !f.priorOpen||!f.sameBounds||!f.nativeContainer||!f.screenBasis||!f.hasClip||!f.identitySublayers)return false;
 return hypot(f.x-f.oldX,f.y-f.oldY)<.05&&hypot(f.ax-f.oldAX,f.ay-f.oldAY)<.0001&&hypot(f.cx-f.oldCX,f.cy-f.oldCY)<.05;
}
static inline bool BFSCScaleMatch(double x,double y,double oldX,double oldY){
 return isfinite(x)&&isfinite(y)&&x>=2&&y>=2&&x<=50&&y<=50&&fabs(x-oldX)<.02&&fabs(y-oldY)<.02;
}
