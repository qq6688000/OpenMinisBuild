#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
int main(void){
 unsigned n=0;
 for(unsigned i=0;i<48;i++){
  BF19Coord stale={i/8+1,i%8+1},right={i/6+1,i%6+1};
  int changed=0;
  BF19Coord fixed=BF19PortraitCoord(stale,i,1,&changed);
  assert(fixed.row==right.row&&fixed.col==right.col);
  assert(changed==(stale.row!=right.row||stale.col!=right.col));
  assert(BF19PortraitIndex((right.row-1)*8+right.col-1,right,1)==i);
  assert(BF19PortraitIndex(i,right,1)==i);
  for(int verified=0;verified<2;verified++){
   for(int row=0;row<=9;row++)for(int col=0;col<=9;col++){
    BF19Coord a={row,col},b=BF19PortraitCoord(a,i,verified,&changed);
    if(verified&&a.row==stale.row&&a.col==stale.col)assert(b.row==right.row&&b.col==right.col);
    else assert(b.row==a.row&&b.col==a.col&&!changed);
    n++;
   }
  }
 }
 BF19Coord a={7,1};int changed=1;
 BF19Coord b=BF19PortraitCoord(a,48,1,&changed);
 assert(b.row==7&&b.col==1&&!changed);
 printf("%u coordinate cases; all 48 indexes roundtrip in portrait; other maps unchanged\n",n);
}
