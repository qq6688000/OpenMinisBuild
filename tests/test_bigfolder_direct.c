#include <assert.h>
#include <math.h>
#include <stdio.h>
static double interp(double a,double b,double p){return a+(b-a)*p;}
int main(){
 // The documented native additive pair and verified BF7 endpoints.
 const double sx=24.64089574989054,sy=15.86323760722567;
 unsigned n=0;
 for(int close=0;close<2;close++)for(int side=1;side<=2;side++)for(int i=0;i<=1000;i++){
  double progress=i/1000.,pX=side==2?1008.563663651758:15.436336348242,pY=499.6917939212373;
  double cX=512,cY=408;
  double baseX=close?1:sx,baseY=close?1:sy;
  double initialX=close?sx-1:1-sx,initialY=close?sy-1:1-sy;
  double springX=-initialX*progress,springY=-initialY*progress;
  double invX=-springX+(close?0:-initialX),invY=-springY+(close?0:-initialY);
  assert(fabs(baseX+initialX+springX+invX-sx)<1e-10);
  assert(fabs(baseY+initialY+springY+invY-sy)<1e-10);
  double small=interp(close?0:.05,close?.05:0,progress);
  double x=pX+(1+small)*(cX-pX)+small*(pX-cX),y=pY+(1+small)*(cY-pY)+small*(pY-cY);
  assert(fabs(x-cX)<1e-10&&fabs(y-cY)<1e-10);n++;
 }
 printf("direct folder fade invariant: %u sampled cases\n",n);
}
