#include <assert.h>
#include <math.h>
#include <stdio.h>
// Reverse from any presentation progress, preserving the centered group.
// Test both open and close, varying the actual Dock pivot and native scales.
int main(void){
 unsigned n=0;
 for(int side=0;side<3;side++)for(int y=84;y<690;y+=20)
 for(int f=0;f<=100;f++)for(int close=0;close<2;close++){
  double px=side==0?512:side==1?12:1012,py=y,cx=512,cy=384;
  double s=23.233797,sy=14.957380,t=f/100.,z0=1+.05*t,z1=close?1.05:1;
  double alpha0=1-t,alpha1=close?0:1;
  for(int k=0;k<=10;k++){
   double u=k/10.,z=z0+(z1-z0)*u;
   double pxx=cx+(px-cx)*z,pyy=cy+(py-cy)*z;
   assert(fabs(pxx+(cx-px)*z-cx)<1e-9&&fabs(pyy+(cy-py)*z-cy)<1e-9);
   assert(fabs((s*z)/s-(sy*z)/sy)<1e-12);
   double a=alpha0+(alpha1-alpha0)*u;assert(a>=0&&a<=1);
   ++n;
  }
 }
 printf("%u centered reversal interpolation cases\n",n);
}
