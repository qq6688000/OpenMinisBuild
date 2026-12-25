#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMSideFolderContextRule.h"
int main(void){
 unsigned n=0;
 for(int s=0;s<4;s++)for(int flags=0;flags<128;flags++){
  int yes=DMFCEligible(s,flags&1,flags&2,flags&4,flags&8,flags&16,flags&32,flags&64,.590989,0,0,.590989,0,0);
  assert(yes==((s==1||s==2)&&flags==127));n++;
 }
 for(int s=1;s<=2;s++)for(int j=1;j<=300;j++){
  double a=j*.01;
  assert(DMFCEligible(s,1,1,1,1,1,1,1,a,0,0,a,0,0)==(a>=.05&&a<=3));
  assert(!DMFCEligible(s,1,1,1,1,1,1,1,a,0,.1,a,0,0));
  assert(!DMFCEligible(s,1,1,1,1,1,1,1,a,0,0,a,.1,0));n+=3;
 }
 printf("folder scope and transforms: %u cases pass\n",n);
}
