#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
// Check six rows within the same screen, holding the observed row
// pitch and icon size fixed. Native spacing itself is device-owned.
int main(void){
 const double x0=75,y0=75,dx=111.5,dy=107.25,icon=64;
 BFRect r=BFOuterRect((BFRect){0},(BFRect){0,0,1024,768},BFPanel(1024,768));
 assert(r.x==46&&r.y==30.375&&r.w==932&&r.h==707.25);
 assert(BFLandscapeCols==8&&BFLandscapeRows==6&&BFCapacity==48);
 unsigned n=0;
 for(int row=0;row<BFLandscapeRows;row++)for(int col=0;col<BFLandscapeCols;col++){
  double x=x0+dx*col,y=y0+dy*row;
  assert(x-icon/2>=0&&x+icon/2<=r.w);
  assert(y-icon/2>=0&&y+icon/2+18<=r.h);
  for(int k=0;k<=100;k++){
   double z=1+.05*k/100,px=512+(r.x+x-512)*z,py=384+(r.y+y-384)*z;
   assert(isfinite(px)&&isfinite(py));
   assert(fabs((384+(r.y+y+dy-384)*z)-py-dy*z)<1e-10);
   n++;
  }
 }
 assert(dy>icon+18);
 BFSize base=BFPanelBase(1024,768);assert(base.height==600&&BFRowPitch(base)==dy);
 // Retain the original title center at 56pt; first-row icon top
 // 73.375pt, last row center 641.625pt. Screen menu bar remains above it.
 double title=384-base.height/2-28;assert(title==56);
 assert(r.y+y0-icon/2>=title+12);
 assert(r.y+y0+5*dy+icon/2+18<768);
 assert(fabs((r.y+y0)+(r.y+y0+5*dy)-2*(84+y0+2*dy))<1e-9);
 printf("%u six-row centered scale cases; 932x707.25 panel and unchanged 107.25 pitch, 48 capacity\n",n);
}
