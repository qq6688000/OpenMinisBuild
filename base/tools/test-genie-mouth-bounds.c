// SPDX-License-Identifier: GPL-3.0-only
#include <assert.h>
#include <stdio.h>
#include "../statusbar/MSBDGenieGeometry.h"

typedef struct { double lo, hi; } Pair;
static Pair outlineCross(MSBDGenieDockFlow f,double cross,double target,double t,double x) {
    double open=MSBDGenieFlowOpen(f,t,x);
    return (Pair){(target-cross*f.aperture*.5)*(1.-open), (target+cross*f.aperture*.5)*(1.-open)+cross*open};
}
static double simulate(int direction,double len,double cross,double offset,double gap) {
    double a=direction==MSBDGenieLeft ? 0. : len,b=len-a;
    double target=a+(a>b ? gap : -gap);
    MSBDGenieDockFlow flow=MSBDGenieDockFlowFor(direction,a,b,target,cross,49,52);
    assert(flow.enabled);
    double oldLo=fmin(0.,offset)-3.,oldHi=fmax(cross,offset+1.)+3.;
    double lo=oldLo,hi=oldHi,needed=0.;
    Pair points[57][97];
    for(int j=0;j<=56;++j) {
        double t=j/56.;
        MSBDGenieFlowFrame f=MSBDGenieFlowAt(flow,t,a,b,target);
        double L=MSBDGenieFlowClip(flow,f.mouth),R=MSBDGenieFlowClip(flow,f.end);
        for(int i=0;i<=96;++i) {
            Pair p=outlineCross(flow,cross,offset,t,L+(R-L)*i/96.);
            points[j][i]=p;
            needed=fmax(needed,fmax(oldLo-p.lo,p.hi-oldHi));
            lo=fmin(lo,p.lo-2.);hi=fmax(hi,p.hi+2.);
        }
    }
    // A coordinate interpolated between any two matching outline keyframes
    // remains in the viewport computed from their union, with AA clearance.
    for(int j=0;j<56;++j) for(int i=0;i<=96;++i) for(int k=0;k<=4;++k) {
        double t=k*.25;
        double l=points[j][i].lo*(1.-t)+points[j+1][i].lo*t;
        double r=points[j][i].hi*(1.-t)+points[j+1][i].hi*t;
        assert(l>=lo+1.99 && r<=hi-1.99);
    }
    return needed;
}
int main(void){
    // Off-axis windows like the clips: tall narrow window to bottom and a
    // short low window to an icon up/right. Dimensions here are schematic.
    double bottom=simulate(MSBDGenieBottom,635,310,600,62);
    double right=simulate(MSBDGenieRight,520,410,-175,56);
    double left=simulate(MSBDGenieLeft,520,410,-175,56);
    assert(bottom>10. && right>10. && left>10.);
    assert(simulate(MSBDGenieBottom,605,480,230,90)<1e-8);
    printf("Old viewport cuts %.1f/%.1f/%.1f pt (schematic bottom/right/left). New viewport contains the visible contour.\n",bottom,right,left);
    for(int dir=0;dir<3;dir++)
      for(int cross=78;cross<850;cross+=47)
        for(int d=-200;d<1100;d+=49)
          simulate(dir,400,cross,d,60);
    puts("Bounds checked for 1,300+ aspect/target combinations and interpolated keyframes.");
}
