// SPDX-License-Identifier: GPL-3.0-only
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../statusbar/MSBDGenieGeometry.h"
#include "../statusbar/MSBDGenieMeshMapping.h"

int main(void) {
    unsigned checks=0;
    for (int edge=0;edge<=2;edge++) {
        int H=edge!=MSBDGenieBottom, low=edge==MSBDGenieLeft;
        for (int width=180;width<=1300;width+=190)
        for (int height=90;height<=1030;height+=150)
        for(int gap=0;gap<950;gap+=77) {
            double len=H ? width : height, cross=H ? height : width;
            double near=low ? 0. : len, far=low ? len : 0.;
            double target=low ? -gap : len+gap;
            MSBDGenieDockFlow flow=MSBDGenieDockFlowFor(edge,near,far,target,cross,61,34);
            for (unsigned key=0;key<=56;key++) {
                double t=key/56.;
                MSBDGenieFlowFrame pose=MSBDGenieFlowAt(flow,t,near,far,target);
                double prev=-INFINITY;
                for(unsigned j=0;j<=96;++j) {
                    double u=j/96., pos=MSBDGenieMeshAlong(pose.mouth,pose.end,u,low);
                    // Same screen coordinate as the old strip at the same texture position.
                    double old=pose.mouth+(pose.end-pose.mouth)*(low ? u : 1.-u);
                    assert(isfinite(pos)&&pos>=prev-1e-10&&fabs(pos-old)<1e-10);
                    if (!key) assert(fabs(pos-len*u)<1e-10);
                    prev=pos;
                    double q=flow.enabled ? MSBDGenieFlowOpen(flow,t,pos) : 1.;
                    double e0=19.*(1.-q),e1=40.*(1.-q)+cross*q;
                    MSBDMeshVertex a=MSBDGenieMeshVertexAt(H,pos,e0,u,0.,-11,-7,width+22,height+14);
                    MSBDMeshVertex b=MSBDGenieMeshVertexAt(H,pos,e1,u,1.,-11,-7,width+22,height+14);
                    assert(isfinite(a.x)&&isfinite(a.y)&&isfinite(b.x)&&isfinite(b.y));
                    if(H) {assert(a.x==b.x&&a.y>=b.y); assert(a.u==(float)u&&b.u==(float)u&&a.v==0&&b.v==1);}
                    else {assert(a.y==b.y&&a.x<=b.x); assert(a.v==(float)u&&b.v==(float)u&&a.u==0&&b.u==1);}
                }
                ++checks;
            }
        }
    }
    printf("%u edge poses: orientation, source UVs, shared section monotonicity and original strip positions agree.\n",checks);
}
