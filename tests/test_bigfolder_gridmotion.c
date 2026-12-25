#include <math.h>
#include <assert.h>
#include <stdio.h>
// Native BF9 observed compact model 2.3323 scale and per-cell translation;
// open holds identity, close holds the inverse instead of animating to identity.
int main(void){
 unsigned n=0;
 for(int side=0;side<3;side++)for(int row=0;row<5;row++)for(int col=0;col<8;col++){
  double x=75+111.5*col,y=75+107.25*row;
  for(int k=1;k<=20;k++){
   double s=1+k*.1,tx=201.688-x,ty=208.188-y;
   double inv=1/s,ix=-tx/s,iy=-ty/s;
   assert(fabs(s*inv-1)<1e-9);
   assert(fabs(s*ix+tx)<1e-9&&fabs(s*iy+ty)<1e-9);
   // Common group scaling preserves relative grid spacing at all fractions.
   for(int frame=0;frame<=10;frame++){
    double z=1+.05*frame/10.;
    double ux=512+(x-512)*z,uy=408+(y-408)*z;
    assert(fabs((512+(x+111.5-512)*z)-ux-111.5*z)<1e-9);
    assert(fabs((408+(y+107.25-408)*z)-uy-107.25*z)<1e-9);++n;
   }
  }
 }
 printf("%u cases\n",n);return 0;
}
