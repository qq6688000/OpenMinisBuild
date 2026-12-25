#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
int main(void){
 BFSize p=BFPanel(1024,768);assert(p.width==932&&p.height==707.25);assert(BFCapacity==48&&BFCapacity==BFCols*BFRows&&BFCapacity==BFLandscapeCols*BFLandscapeRows);
 BFSize q=BFPanel(768,1024);assert(q.width==704&&q.height==856);
 for(int w=700;w<=1400;w+=4)for(int h=700;h<=1400;h+=4){
  BFSize s=BFPanel(w,h);if(s.width){assert(s.width<=w-64&&s.height<=h-(w>h?60:168));assert(s.width>=680&&s.height>=520);}
 }
 assert(!BFPanel(0,768).width);assert(!BFPanel(1024,0).height);
 assert(BFStockGridSupported(4,4,0,0));assert(BFStockGridSupported(4,4,4,4));assert(!BFStockGridSupported(4,4,0,4));assert(!BFStockGridSupported(4,4,4,0));
 assert(BFExpandedGrid(6,8,0,0));assert(BFExpandedGrid(6,8,8,6));assert(!BFExpandedGrid(6,8,6,8));assert(!BFExpandedGrid(6,8,0,6)); assert(BFPreviousGrid(5,8,0,0));assert(BFPreviousGrid(5,8,8,5));assert(!BFPreviousGrid(5,8,0,5));assert(!BFPreviousGrid(6,8,8,6));
 BFRect b=BFOuterRect((BFRect){268.5,140.5,487,487},(BFRect){0,0,1024,768},p);assert(b.x==46&&b.y==30.375&&b.w==932&&b.h==707.25);
 for(int w=700;w<=1400;w+=7)for(int h=700;h<=1400;h+=7){BFSize p=BFPanel(w,h);if(p.width){BFRect r=BFOuterRect((BFRect){1,2,487,487},(BFRect){0,0,w,h},p);assert(fabs(r.x+r.w/2-w/2.)<1e-8&&fabs(r.y+r.h/2-h/2.)<1e-8);}}
 puts("big folder geometry passed");return 0;
}
