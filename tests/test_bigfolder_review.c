#include <math.h>
#include <assert.h>
#include <stdio.h>
// Replay independent BF11 audit measurements. These are observations,
// not an assumed runtime implementation of Core Animation.
int main(void){
 const double pOpen=754.51060900661741,pClose=851.84279418499727,sy=13.274649;
 assert(fabs((pClose-pOpen)*(1-1/sy)-90)<.00001);
 const double dock[]={59.75,45.57,33.31},dy[]={-30.79,-44.79,-57.20};
 for(unsigned i=1;i<3;i++)assert(fabs((dock[i]-dock[i-1])-(dy[i]-dy[i-1]))<.2);
 const double sx=23.233797,sy2=14.957380,alpha=.016,z=1.05-.05*alpha;
 double rx=(sx*z-22.4610)/(sx-1),ry=(sy2*z-14.4906)/(sy2-1);
 assert(fabs(rx-ry)<.00002);
 assert(.9224/sx<.9&&.9652/sy2<.9);
 printf("BF11 audit replay: hidden source 90pt, native residual %.6f/%.6f, rapid rejection confirmed\n",rx,ry);
}
