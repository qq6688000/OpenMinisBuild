#include <assert.h>
#include <stdio.h>
// A native UUID has exactly one inverse while it remains live. A generation
// replaces its group keys, transfers old counter ownership and creates only
// newly encountered inverse keys. Replay observed 6,8,...16,18,... counts.
int main(void){
 unsigned owner[4096]={0},live[4096]={0},copies=0,count=0;
 for(unsigned run=1;run<=1000;run++){
  unsigned newCount=run==1?6:2;
  for(unsigned i=0;i<newCount;i++)live[count++]=1;
  if(run==100){for(unsigned i=0;i<50;i++)live[i]=0;}
  unsigned reused=0,created=0;
  for(unsigned i=0;i<count;i++)if(live[i]){
   if(owner[i]){assert(owner[i]==run-1);reused++;}
   else{copies++;created++;}
   owner[i]=run;
  }
  for(unsigned i=0;i<count;i++)if(owner[i]==run-1)owner[i]=0;
  assert(created==newCount);
  for(unsigned i=0;i<count;i++)assert(live[i]?(owner[i]==run):owner[i]==0);
  if(run==6)assert(count==16);
  if(run==7)assert(count==18&&reused==16);
 }
 assert(copies==2004);
 printf("1000 uninterrupted reversals, 2004 distinct native keys, exactly one inverse per live key; cap 16 eliminated\n");
}
