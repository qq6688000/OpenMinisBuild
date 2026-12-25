#include "../statusbar/MSBDGenieGeometry.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
int main(void) {
    const double w=512, h=645, step=1e-5;
    const double targets[]={-1200,-60,0,1,120,322,323,520,645,900,1800};
    const double crosses[]={-1200,-10,0,256,512,530,1800};
    int cases=0;
    assert(MSBDGenieRefPull(.38)==0.);
    assert(MSBDGenieRefPull(.8)>.5);
    assert(MSBDGenieRefPull(1)==1.);
    assert(MSBDGenieRefPull(.39+step)/step < .001);
    assert((1-MSBDGenieRefPull(1-step))/step < .001);
    assert(MSBDGenieRefOpacity(0)==1 && fabs(MSBDGenieRefOpacity(1))<1e-12);
    for (int axis=0;axis<2;++axis) {
        for (int a=0;a<sizeof(targets)/sizeof(targets[0]);++a) {
            for (int b=0;b<sizeof(crosses)/sizeof(crosses[0]);++b) {
                ++cases;
                double target=targets[a], cross=crosses[b], near=target<h/2?0:h, far=h-near;
                double lastOpacity=1.;
                for (int f=0;f<=112;++f) {
                    double t=f/112., prev=-1e20, alpha=MSBDGenieRefOpacity(t);
                    double mouth=MSBDGenieRefAxis(t,0,near,far,target);
                    assert(alpha<=lastOpacity+1e-12); lastOpacity=alpha;
                    for (int r=0;r<=60;++r) {
                        double depth=near==0?r/60.:1-r/60.;
                        double p=MSBDGenieRefAxis(t,depth,near,far,target);
                        double aperture=MSBDGenieRefWidth(t,(p-mouth)/(far-near));
                        double center=MSBDGenieRefCenter(w/2,cross,aperture);
                        assert(p>prev && aperture>=.077-1e-9 && aperture<=1. && isfinite(center));
                        assert(center>=fmin(w/2,cross)-1e-9 && center<=fmax(w/2,cross)+1e-9);
                        if (!f) assert(fabs(p-h*r/60.)<1e-9 && center==w/2 && aperture==1.);
                        if (f==112) assert(fabs(p-target)<6. && aperture<.078);
                        prev=p;
                    }
                }
            }
        }
    }
    printf("%d target/direction cases; no strip crossing, bounded profile and smooth start/end\n",cases);
}
