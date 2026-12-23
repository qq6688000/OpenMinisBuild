#include "FBModel.h"
#include <stdio.h>
#include <limits.h>
static unsigned checks;
#define TEST(x) do{ if (!(x)) { fprintf(stderr,"FAILED: %s\n", #x); return 1; } checks++; }while(0)
int main(void) {
    for(int n=0; n<=3; ++n) TEST(FBHeat(n)==n);
    TEST(FBHeat(-1)==FBUnknown); TEST(FBHeat(4)==FBUnknown); TEST(FBHeat(LONG_MAX)==FBUnknown);
    TEST(FBPercent(-1)==-1); TEST(FBPercent(NAN)==-1); TEST(FBPercent(INFINITY)==-1);
    TEST(FBPercent(.93999999)==94); TEST(FBPercent(.95)==95); TEST(FBPercent(0)==0); TEST(FBPercent(1)==100);
    TEST(!FBCanDim(.13)); TEST(!FBCanDim(.45)); TEST(!FBCanDim(.451)); TEST(FBCanDim(.46)); TEST(!FBCanDim(NAN));
    FBAdjustment a={.9, .45}, blank={0}, err={.88,.88};
    TEST(FBCanUndo(a,.45)); TEST(!FBCanUndo(a,.24)); TEST(!FBCanUndo(a,.68)); TEST(!FBCanUndo(a,NAN));
    TEST(!FBCanUndo(blank,0)); TEST(!FBCanUndo(err,.88)); TEST(!FBCanUndo(a,.46));
    FBSample k={.heat=FBFair,.at=100};
    TEST(FBValidMark(k,100)); TEST(!FBValidMark(k,50)); TEST(FBValidMark(k,100+43199)); TEST(!FBValidMark(k,100+43200));
    TEST(!FBValidMark(k,NAN)); k.heat=FBUnknown; TEST(!FBValidMark(k,202)); k=(FBSample){0}; TEST(!FBValidMark(k,2));
    TEST(FBTrend(0,0)==0); TEST(FBTrend(1,0)==-1); TEST(FBTrend(1,3)==1); TEST(FBTrend(2,4)==2); TEST(FBTrend(-1,1)==2);
    printf("PASS %u model checks\n",checks);
}
