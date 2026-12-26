#pragma once
#include <math.h>
typedef struct { double x,y; } DMFadePoint;
static inline DMFadePoint DMFadePivotOffset(double scale,DMFadePoint pivot,DMFadePoint anchor) {
    return (DMFadePoint){ (1.-scale)*(pivot.x-anchor.x),(1.-scale)*(pivot.y-anchor.y) };
}
static inline double DMFadeScaleEnd(int endpoint) { return endpoint==1?1.:1.05; }
static inline double DMFadeScaleStart(int endpoint) { return endpoint==1?1.05:1.; }
static inline int DMFadeMotionGate(int enabled,int launchpad,int mainScreen,int endpoint,int animated) {
    return enabled&&launchpad&&mainScreen&&(endpoint==0||endpoint==1)&&animated;
}
