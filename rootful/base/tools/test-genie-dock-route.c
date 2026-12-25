#include "../statusbar/MSBDGenieGeometry.h"
#include <assert.h>
#include <stdio.h>

static double width(double t, double d, double len, double dest, double correction) {
    double a = MSBDGenieRefAxis(t, 0., len, 0., dest);
    double x = MSBDGenieRefAxis(t, d, len, 0., dest);
    return MSBDGenieSlimWidth(t, MSBDGenieProfileDepth(t, x, a, -len, correction), .052);
}

int main(void) {
    // Approximate source rectangles and destination centres from the three iPad recordings.
    assert(MSBDGenieFollowsHorizontalDock(216, 448, 312, 460));
    assert(MSBDGenieFollowsHorizontalDock(217, 448, -83, 467));
    for(int x=-1200;x<=1800;x+=15) {
        MSBDGenieRoute bottom=MSBDGenieRouteFor(MSBDGenieBottom,216,448,x,460);
        assert(!bottom.horizontal && !bottom.towardLow && bottom.extraTaper==0.);
        MSBDGenieRoute right=MSBDGenieRouteFor(MSBDGenieRight,216,448,660,x);
        MSBDGenieRoute left=MSBDGenieRouteFor(MSBDGenieLeft,216,448,216-660,x);
        assert(right.horizontal && !right.towardLow && left.horizontal && left.towardLow);
        assert(right.extraTaper==left.extraTaper && right.extraTaper>300.);
    }
    MSBDGenieRoute near=MSBDGenieRouteFor(MSBDGenieRight,216,448,244,330);
    assert(near.extraTaper==0.);
    double extra=MSBDGenieRouteFor(MSBDGenieRight,216,448,660,330).extraTaper;
    int count=0;
    for (int i=0;i<=100;i++) {
        double t=i/100., prev=0.;
        for(int j=0;j<=100;j++) {
            double d=j/100., v=width(t,d,216,660,extra), old=width(t,d,216,660,0.);
            assert(v<=old+1e-12 && v+1e-12>=prev && v>0. && v<=1.);
            if (i==0 || i==100 || j==0) assert(fabs(v-old)<1e-12);
            double right=MSBDGenieRefAxis(t,d,216,0,660), left=MSBDGenieRefAxis(t,d,0,216,-444);
            assert(fabs(right+left-216)<1e-10);
            prev=v;
            count++;
        }
    }
    for(int k=45;k<=65;k+=5){
        double t=k/100., before=width(t,.55,216,660,0.), after=width(t,.55,216,660,extra);
        assert(after<before*.76);
        printf("t=%.2f, mid-span width %.1f%% -> %.1f%%\n", t, before*100, after*100);
    }
    printf("%d shape samples: fixed Dock axis, left/right symmetry, taper and unchanged endpoints\n",count);
}
