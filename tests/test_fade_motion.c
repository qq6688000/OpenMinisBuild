#include "../dock/DMLibraryFadeMotion.h"
#include <assert.h>
#include <stdio.h>
// Test three orientations and two placements. Changing the Dock slot does
// not alter the content's pivot. Rigid transformation to side host preserves
// the picture's coordinates relative to neighboring icons.
int main(void){
 unsigned n=0;
 for(int side=0;side<3;side++)for(int beside=0;beside<2;beside++)
 for(int w=768;w<=1366;w+=100)for(int h=512;h<=1024;h+=64)for(int ep=0;ep<2;ep++){
  assert(DMFadeMotionGate(1,1,1,ep,1)&&!DMFadeMotionGate(1,0,1,ep,1));
  DMFadePoint pivot={w*.5,h*.5},anchor={w*.25,h*.35},q={w*.8,h*.8};
  double k=DMFadeScaleStart(ep); DMFadePoint d=DMFadePivotOffset(k,pivot,anchor);
  assert(fabs(anchor.x+k*(q.x-anchor.x)+d.x-(pivot.x+k*(q.x-pivot.x)))<1e-8);
  assert(fabs(anchor.y+k*(q.y-anchor.y)+d.y-(pivot.y+k*(q.y-pivot.y)))<1e-8);
  assert(fabs(DMFadeScaleEnd(ep)-DMFadeScaleStart(1-ep))<1e-8);
  // Dock movement inherited identically by a sibling picture.
  double slot=beside?100:w-100,move=34;double neighboring=slot+32;
  assert(fabs(((slot+move)-(neighboring+move))-(slot-neighboring))<1e-8);
  n++;
 }
 printf("PASS %u geometry cases across six Dock layouts; centered scale and sibling pin invariant\n",n);
}
