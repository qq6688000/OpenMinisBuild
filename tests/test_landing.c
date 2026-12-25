#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../dock/DMLibraryLanding.h"
static int near(double a,double b){return fabs(a-b)<.011;}
int main(void) {
 double offsets[]={0,-4.25,-8.49,-8.49,0,0,0,0,0,0,0};
 for(int s=1;s<=2;s++){
   DMLibraryXY m={s==1?32:992,103},p={s==1?-38.10:1062.10,733.63};
   for(int i=0;i<11;i++){
     DMLibraryXY q={p.x,p.y+offsets[i]},t=DMLibrarySideLanding(s,m,p,q,64);
     assert(near(t.x,m.x+offsets[i])&&near(t.y,m.y));
     printf("side=%d group=%d from (%.2f,%.2f) -> (%.2f,%.2f)\n",s,i+1,m.x,m.y+offsets[i],t.x,t.y);
   }
   for(int x=-12;x<=12;x++)for(int y=-12;y<=12;y++){
     double dx=s==1?-y:y,dy=x;
     DMLibraryXY t=DMLibrarySideLanding(s,m,p,(DMLibraryXY){p.x+dx,p.y+dy},64);
     assert(near(t.x,m.x+x)&&near(t.y,m.y+y));
   }
 }
 assert(isnan(DMLibrarySideLanding(0,(DMLibraryXY){1,2},(DMLibraryXY){3,4},(DMLibraryXY){3,4},64).x));
 puts("PASS 22 measured side source offsets and 1250 inverse-transform checks; bottom excluded");
}
