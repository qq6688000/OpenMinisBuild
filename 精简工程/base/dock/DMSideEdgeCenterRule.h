#pragma once
#include <math.h>
// Pure local-coordinate rule: C and M share width at both native endpoints.
// Only when M has settled but C's presentation width is still overshooting,
// center the C subtree without changing either width. The max is a safety cap.
static inline double DMECOffset(int side,int opening,double mw,double cw,double mp,double cp) {
    if (!((side==2&&opening)||(side==1&&!opening))) return 0.;
    if(!isfinite(mw)||!isfinite(cw)||!isfinite(mp)||!isfinite(cp)||
       mw<=0||cw<=0||mp<=0||cp<=0||fabs(mw-cw)>0.001||fabs(mw-mp)>0.001) return 0.;
    double v=(mp-cp)*.5;
    if(fabs(v)<.002||fabs(v)>.5) return 0.;
    return v;
}
