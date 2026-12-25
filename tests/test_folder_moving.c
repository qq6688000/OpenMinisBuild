#include "../dock/DMFolderGeometry.h"
#include <assert.h>
#include <stdio.h>
static void near(DFPoint a,DFPoint b){assert(DFNear(a,b,.0001));}
int main(void){
 const double s=14.33462084477959;
 const DFPoint center={512,384},wrong={384,512},visible={991.48684622611961,522.98684622611961}, hidden={1059.98684622611961,522.98684622611961}, no={NAN,NAN};
 const DFPoint openRaw={1037.0439605451177,523.81078013125352}, closeRaw={1110.6809644987636,523.81078013125352};
 DFPoint n,l,p;
 // Actual folder2 log: pure desktop dock hidden by 68.5 points.
 near(DFNativeSource(openRaw,wrong,s),visible);near(DFNativeSource(closeRaw,wrong,s),hidden);
 assert(DFCorrectMovingPivot(hidden,visible,visible,openRaw,wrong,center,s,2,1024,120,false,&n,&l,&p));
 near(n,visible);near(l,visible);near(DFZoomPoint(l,p,s),center);near(DFZoomPoint(l,p,1),visible);
 assert(DFCorrectMovingPivot(visible,hidden,visible,closeRaw,wrong,center,s,2,1024,120,true,&n,&l,&p));
 near(n,hidden);near(l,visible);near(DFZoomPoint(l,p,s),center);near(DFZoomPoint(l,p,1),visible);
 // Opening model source already moved, presentation not available.
 assert(DFCorrectMovingPivot(hidden,no,visible,openRaw,wrong,center,s,2,1024,120,false,&n,&l,&p));
 // With window: no drift and no sublayer translation.
 assert(DFCorrectMovingPivot(visible,visible,visible,openRaw,wrong,center,s,2,1024,120,true,&n,&l,&p));
 near(n,l);near(p,(DFPoint){1027.4448874638526,533.40985321251867});
 // Both side axes, different positions/widths, varying native zoom scale.
 int count=0;
 for(int side=1;side<=2;side++)for(double y=64;y<704;y+=32)for(double drift=0;drift<=100;drift+=5)for(double scale=4;scale<=20;scale+=2){
   DFPoint v={side==1?32.5:991.5,y},h={v.x+(side==1?-drift:drift),y},w={side==1?640:384,512};
   DFPoint r={h.x+(h.x-w.x)/(scale-1),h.y+(h.y-w.y)/(scale-1)};
   assert(DFCorrectMovingPivot(v,h,v,r,w,center,scale,side,1024,130,true,&n,&l,&p));
   near(n,h);near(l,(h.x<0||h.x>1024)?v:h);near(DFZoomPoint(l,p,scale),center);near(DFZoomPoint(l,p,1),l);count++;
 }
 assert(!DFCorrectMovingPivot(no,no,no,openRaw,wrong,center,s,2,1024,120,false,&n,&l,&p));
 assert(!DFCorrectMovingPivot((DFPoint){991,650},no,(DFPoint){991,650},openRaw,wrong,center,s,2,1024,120,false,&n,&l,&p));
 assert(!DFCorrectMovingPivot(visible,visible,visible,openRaw,center,center,s,2,1024,120,false,&n,&l,&p));
 printf("PASS measured moving Dock 68.5pt, %d variable-side cases, unrelated/unverified geometry rejected\n",count);
}
