// Verify the reverse uses the very same forward samples in the opposite order.
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../statusbar/MSBDGenieGeometry.h"
int main(void){
 unsigned cases=0;
 for(int side=0;side<3;++side)
  for(int length=108;length<=950;length+=37)
   for(int gap=3;gap<=950;gap+=49)
    for(int icon=26;icon<102;icon+=10){
      const double near=side==MSBDGenieLeft?0:length,far=side==MSBDGenieLeft?length:0;
      const double target=side==MSBDGenieLeft?-gap:length+gap, cross=520;
      const MSBDGenieDockFlow f=MSBDGenieDockFlowFor(side,near,far,target,cross,icon,icon);
      assert(f.enabled);
      double previousSpan=-1.;
      for(unsigned j=0;j<57;++j){
        const double stamp=MSBDGenieSampleTime(j,57,0), u=MSBDGenieSampleTime(j,57,1);
        assert(u==MSBDGenieSampleTime(56-j,57,0));
        if(j){assert(stamp>MSBDGenieSampleTime(j-1,57,0));}
        MSBDGenieFlowFrame frame=MSBDGenieFlowAt(f,u,near,far,target);
        MSBDGenieFlowFrame forward=MSBDGenieFlowAt(f,MSBDGenieSampleTime(56-j,57,0),near,far,target);
        assert(frame.mouth==forward.mouth && frame.end==forward.end);
        double front=MSBDGenieFlowClip(f,frame.mouth), back=MSBDGenieFlowClip(f,frame.end);
        double span=fabs(front-back);
        double alpha=1. - MSBDGenieSettle((u - .966) / .034);
        assert(alpha>=-1e-12 && alpha<=1.+1e-12);
        if(j==0){assert(fabs(alpha)<1e-12 && span<1e-8);}
        if(j==56){assert(span==length && alpha==1.);}
        // R5's tail leaves the fixed aperture without a sudden empty frame.
        assert(span>=previousSpan-1e-8 || u<.52);
        previousSpan=span;
      }
      ++cases;
    }
 printf("%u routes: increasing display times, exact R5 pose order reversed, hidden icon start, full rectangle end.\n",cases);
}
