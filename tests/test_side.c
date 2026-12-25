#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../dock/DMLibrarySideXY.h"
#include "../dock/DMLibrarySourceX.h"
int main(void) {
 double real[][15]={{1,32,103,-38.1,733.63,-38.1,733.63,-168.47,1002.73,-38.1,733.63,381.63,653.1,512,384},
{1,32,103,-38.1,733.63,-38.1,725.14,-168.47,994.24,-38.1,725.14,381.63,653.1,512,384},
{1,32,103,-38.1,733.63,-38.1,733.63,-168.47,1004.56,-38.1,735.46,381.63,653.1,512,384},
{1,32,103,-8.95,447.42,-8.95,447.42,-425.53,687.36,-8.95,447.42,95.42,623.95,512,384},
{1,32,103,-8.95,447.42,-8.95,438.92,-425.53,678.87,-8.95,438.92,95.42,623.95,512,384},
{1,32,103,-8.95,447.42,-8.95,447.42,-425.53,689.19,-8.95,449.25,95.42,623.95,512,384},
{2,992,103,1062.1,733.63,1062.1,733.63,1192.47,-97.47,1062.1,733.63,642.37,-447.1,512,384},
{2,992,103,1062.1,733.63,1062.1,725.14,1192.47,-105.97,1062.1,725.14,642.37,-447.1,512,384},
{2,992,103,1062.1,733.63,1062.1,733.63,1192.47,-95.64,1062.1,735.46,642.37,-447.1,512,384},
{2,992,103,1047.97,649.37,1047.97,649.37,1262.6,-167.6,1047.97,649.37,726.63,-432.97,512,384},
{2,992,103,1047.97,649.37,1047.97,640.88,1262.6,-176.09,1047.97,640.88,726.63,-432.97,512,384},
{2,992,103,1047.97,649.37,1047.97,649.37,1262.6,-165.77,1047.97,651.2,726.63,-432.97,512,384}};
 double maxerr=0;
 for(unsigned i=0;i<sizeof(real)/sizeof(*real);i++){
  double *r=real[i]; int side=(int)r[0];
  DMLibraryXY m={r[1],r[2]},p={r[3],r[4]},q={r[5],r[6]},actual={r[7],r[8]},pod={r[9],r[10]},wp={r[11],r[12]},wm={r[13],r[14]};
  DMLibraryXY source=DMLibrarySideSourceDelta(side,1024,768,m,p,q,64),undo=DMLibrarySideWrapperUndo(1024,768,wm,wp,0);
  assert(source.x!=0||source.y!=0);
  double rx=actual.x+source.x+undo.x,ry=actual.y+source.y+undo.y;
  double tx=m.x+pod.x-p.x,ty=m.y+pod.y-p.y;
  maxerr=fmax(maxerr,fmax(fabs(rx-tx),fabs(ry-ty)));
  printf("side=%d source=(%.2f,%.2f) undo=(%.2f,%.2f) predicted=(%.2f,%.2f) expected=(%.2f,%.2f)\n",side,source.x,source.y,undo.x,undo.y,rx,ry,tx,ty);
 }
 assert(maxerr<.021);
 printf("Real data max error %.4f pt\n",maxerr);
 for(int w=640;w<=1440;w+=100) for(int h=600;h<=1200;h+=100) for(int side=1;side<=2;side++) {
  DMLibraryXY m={side==1?32:w-32,h*.12},p={side==1?-40:w+40,h*.92},q={p.x,p.y-9};
  DMLibraryXY d=DMLibrarySideSourceDelta(side,w,h,m,p,q,40);
  assert(fabs(q.x+d.x-m.x)<1e-8 && fabs(q.y+d.y-(m.y-9))<1e-8);
  DMLibraryXY wm={w*.5,h*.5},wp={wm.x+(side==1?-120:120),wm.y+(side==1?260:-590)};
  DMLibraryXY u=DMLibrarySideWrapperUndo(w,h,wm,wp,0);
  assert(fabs(wp.x+u.x-wm.x)<1e-8 && fabs(wp.y+u.y-wm.y)<1e-8);
 }
 DMLibraryXY reject=DMLibrarySideSourceDelta(0,1024,768,(DMLibraryXY){32,103},(DMLibraryXY){-38,733},(DMLibraryXY){-38,733},64);
 assert(reject.x==0&&reject.y==0);
 puts("PASS side real + geometry; bottom formula untouched");
}
