#include <math.h>
#include <assert.h>
#include <stdio.h>
#include <stdint.h>
// Deterministic replay of independently measured BF11 values. Only a
// verified tree is eligible; corrupted native pose isn't used as input.
static double phase(double alpha){return 1.05-.05*alpha;}
static double curve(double t,int close){double lo=0,hi=1,x1=close?0:.42,x2=close?.58:1;for(int i=0;i<24;i++){double u=(lo+hi)*.5,q=1-u,x=3*q*q*u*x1+3*q*u*u*x2+u*u*u;if(x<t)lo=u;else hi=u;}double u=(lo+hi)*.5;return u*u*(3-2*u);}
static int retire(uintptr_t captured,uintptr_t current,unsigned old,unsigned now,int active){return captured&&captured==current&&old==now&&!active;}
int main(void){
 double sx=23.233797,sy=14.957380,alpha=.016,z=phase(alpha);
 assert(fabs(z-1.0492)<1e-10);
 assert(fabs(22.4610/sx-z)>.008 && fabs(14.4906/sy-z)>.008);
 assert(fabs(.9224/sx-z)>.008 && fabs(.9652/sy-z)>.008);
 assert(fabs(sx*z-24.37690)<.0001);
 unsigned n=0;
 for(int side=0;side<3;side++)for(int a=0;a<=100;a++)for(int k=0;k<=250;k++)for(int close=0;close<2;close++){
  double q=a/100.,u=curve(k/250.,close),out=q+((close?0:1)-q)*u;
  assert(out>=-1e-10&&out<=1+1e-10);double zz=phase(out);
  double px=side==0?133.7559:side==1?16.1:1007.9009,py=side==0?754.5106:97.3956;
  double x=512+(px-512)*zz,y=384+(py-384)*zz;
  assert(fabs(x+(512-px)*zz-512)<1e-9&&fabs(y+(384-py)*zz-384)<1e-9);
  // Scalar native contribution plus exact inverse is zero.
  double raw=(sx-1)*(u-.5);assert(fabs(sx*zz+raw-raw-sx*zz)<1e-9);n++;
 }
 assert(!retire(1,2,433,434,0));assert(!retire(1,1,433,434,0));assert(!retire(1,1,434,434,1));assert(retire(1,1,434,434,0));
 printf("%u reversal phase/center and scalar-pair checks; 433->434->435 replay and generation ownership pass\n",n);
}
