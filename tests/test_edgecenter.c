#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../base/dock/DMSideEdgeCenterRule.h"
int main(void){
    assert(fabs(DMECOffset(2,1,44,44,44,43.696707607802459)-.15164619609877)<1e-9);
    assert(fabs(DMECOffset(1,0,64,64,64,64.125604457965437)+.06280222898272)<1e-9);
    unsigned n=0;
    for(int side=0;side<3;side++)for(int op=0;op<2;op++)
    for(int k=0;k<3;k++)for(int i=-100;i<=100;i++){
        double w=32+16*k, d=i*.01,mp=w,cp=w+d;
        double a=DMECOffset(side,op,w,w,mp,cp);
        int expected=((side==2&&op)||(side==1&&!op))&&fabs(d)>=.004&&fabs(d)<=1.0;
        if(expected){assert(fabs((cp-mp)*.5+a)<1e-9);}
        else assert(a==0);
        assert(DMECOffset(side,op,w,w,mp+.01,cp)==0);
        assert(DMECOffset(side,op,w,w+.01,mp,cp)==0);
        n++;
    }
    assert(DMECOffset(2,1,44,44,NAN,44)==0);
    printf("edge center: %u geometry/scope cases passed\n",n);
}
