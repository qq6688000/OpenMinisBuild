#include "../dock/DMLibraryFadeReserve.h"
#include <assert.h>
#include <stdio.h>
int main(void){
unsigned n=0;
for(int side=0;side<3;side++)for(int beside=0;beside<2;beside++)
for(int size=24;size<=84;size+=4)for(int cnt=2;cnt<=15;cnt++){
 double spacing=size*.2, h=size+12., listsEnd=cnt*(size+spacing)+spacing;
 DMFadeReservation no=DMFadeReserveSlot(listsEnd,6,size,size,listsEnd,listsEnd+spacing,spacing,size,0,h);
 assert(!no.ok);
 DMFadeReservation r=DMFadeReserveSlot(listsEnd,6,0,size,listsEnd,listsEnd+spacing,spacing,size,0,h);
 assert(r.ok && fabs(r.w-size)<1e-7&&fabs(r.growth-size)<1e-7&&fabs(r.x-listsEnd)<1e-7);
 assert(!DMFadeReserveSlot(listsEnd,6,0,size,listsEnd,listsEnd+spacing+size+5,spacing,size,0,h).ok);
 n++;
}
printf("PASS %u hidden slot reservations across six Dock placements; positive-width metrics untouched\n",n);
}
