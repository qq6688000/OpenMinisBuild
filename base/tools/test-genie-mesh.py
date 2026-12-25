"""Compile the renderer's actual geometry with Core Animation types stubbed."""
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

root=Path(__file__).resolve().parent
src=root/'src'/'statusbar'
if not src.exists(): src=root.parent/'statusbar'
h=(src/'MSBDGenieMinimize.h').read_text()
fn=h[h.index('typedef struct { double left, right; } MSBDGenieEdgePair;'):h.index('static inline NSArray *MSBDGenieOutline')]
prologue=r'''
#include "MSBDGenieGeometry.h"
#include <assert.h>
#include <stdio.h>
typedef int BOOL;
typedef struct {
  double m11,m12,m13,m14,m21,m22,m23,m24,m31,m32,m33,m34,m41,m42,m43,m44;
} CATransform3D;
static const CATransform3D CATransform3DIdentity={.m11=1,.m22=1,.m33=1,.m44=1};
'''
main=r'''
static void point(CATransform3D m, double x, double y, double *px, double *py) {
    double q=x*m.m14+y*m.m24+m.m44;
    assert(q>0 && isfinite(q));
    *px=(x*m.m11+y*m.m21+m.m41)/q;
    *py=(x*m.m12+y*m.m22+m.m42)/q;
}
int main(void) {
  const double L=743,C=902;
  const double targets[]={-315,-8,90,460,738,790,1050}, across[]={-90,40,440,1010};
  double biggestUnderfill=0.;
  int cases=0;
  for(int h=0;h<2;h++)
    for(int mode=0;mode<2;mode++)
    for(int u=0;u<7;u++)
      for(int v=0;v<4;v++) {
        ++cases; double aperture=MSBDGenieMouth(C, 33.);
        double dest=mode?(u<2?-1600+u*80:2400+u*90):targets[u],cx=across[v];
        int edge=mode?(dest<0?MSBDGenieLeft:MSBDGenieRight):MSBDGenieAuto;
        double extra=MSBDGenieRouteFor(edge,L,C,dest,cx).extraTaper;
        double n=dest<L*.5?0:L,f=L-n;
        if (mode && !h && dest > L) edge=MSBDGenieBottom;
        MSBDGenieDockFlow flow=MSBDGenieDockFlowFor(edge,n,f,dest,C,36,33);
        for(int t=0;t<=56;t++) {
          double q=t/56., pad=.7*MSBDGenieEase(q/.15);
          MSBDGenieFlowFrame frame=MSBDGenieFlowAt(flow,q,n,f,dest);
          double mouth=frame.mouth, dir=f-n;
          double ends[2]={0,0};
          for(int tile=0;tile<60;tile++) {
            double e=(double)tile/60,g=(double)(tile+1)/60;
            if(n!=0){e=1-e;g=1-g;}
            double a=mouth+(frame.end-mouth)*e, b=mouth+(frame.end-mouth)*g;
            assert(a<b);
            MSBDGenieEdgePair left=MSBDGenieFlowEdges(flow,q,a,mouth,dir,C,cx,aperture,extra);
            MSBDGenieEdgePair right=MSBDGenieFlowEdges(flow,q,b,mouth,dir,C,cx,aperture,extra);
            left.left-=pad;left.right+=pad;right.left-=pad;right.right+=pad;
            CATransform3D m=MSBDGeniePatchTransform(h,a,b,left,right);
            for(int k=0;k<2;k++) {
                double x,y,pa,pc;
                point(m,h?0:k,h?k:0,&x,&y);pa=h?x:y;pc=h?y:x;
                assert(fabs(pa-a)<1e-8 && fabs(pc-(k?left.right:left.left))<1e-8);
                if(tile) assert(fabs(pc-ends[k])<1e-8);
                point(m,h?1:k,h?k:1,&x,&y);pa=h?x:y;pc=h?y:x;
                assert(fabs(pa-b)<1e-8 && fabs(pc-(k?right.right:right.left))<1e-8);
                ends[k]=pc;
                for(int j=1;j<4;j++){
                    double step=j*.25;
                    point(m,h?step:k,h?k:step,&x,&y);pa=h?x:y;pc=h?y:x;
                    MSBDGenieEdgePair outline=MSBDGenieFlowEdges(flow,q,pa,mouth,dir,C,cx,aperture,extra);
                    biggestUnderfill=fmax(biggestUnderfill,k?outline.right-pc:pc-outline.left);
                }
            }
          }
        }
      }
    assert(biggestUnderfill<.5);
    printf("%d mesh direction/target cases: exact shared edges; worst curve underfill %.4f pt\n",cases,biggestUnderfill);
}
'''
with TemporaryDirectory() as td:
    d=Path(td)
    (d/'mesh.c').write_text(prologue+fn+main)
    subprocess.run(['cc','-std=c11','-O2','-I',str(src),str(d/'mesh.c'),'-lm','-o',str(d/'mesh')],check=True)
    subprocess.run([str(d/'mesh')],check=True)
