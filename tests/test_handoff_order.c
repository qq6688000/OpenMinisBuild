#include "../base/dock/DMSideHandoffOrderRule.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    int n=0;
    for(int side=0;side<4;side++)for(int app=0;app<2;app++)for(int portal=0;portal<2;portal++)
      for(int h=-1;h<9;h++)for(int old=-1;old<9;old++)for(int mov=-1;mov<9;mov++){
        int expected=(side==1||side==2)&&app&&portal&&h>=0&&h<old&&old<mov;
        assert(DMHOShouldOrder(side,app,portal,h,old,mov)==expected);n++;
      }
    assert(DMHOShouldOrder(2,1,1,0,1,2)); // measured side
    assert(!DMHOShouldOrder(0,1,1,0,1,-1)); // measured bottom
    assert(!DMHOShouldOrder(2,0,0,0,1,2)); // finder / trash
    printf("PASS %d order guard combinations\n",n);return 0;
}
