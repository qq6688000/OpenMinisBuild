#include "../dock/DMLibraryStackDirection.h"
#include <assert.h>
#include <stdio.h>
static int close2(DMLibraryXY a,DMLibraryXY b) {return hypot(a.x-b.x,a.y-b.y)<1e-7;}
int main(void) {
    unsigned n=0;
    for (int side=0;side<=2;side++) for(int width=24;width<=120;width++) for(int layer=1;layer<=2;layer++){
        double d=width*layer/8.;
        DMLibraryXY want=side==0?(DMLibraryXY){0,-d}:(DMLibraryXY){side==1?-d:d,0};
        assert(close2(DMLibraryStackVector(side,d),want)); n++;
    }
    DMLibraryXY a={132.75,732.25},raw={122.63,732.25};
    DMLibraryXY t=DMLibraryStackTarget(0,3,a,raw,32);
    assert(close2(t,(DMLibraryXY){132.75,722.13}));
    assert(close2(t,DMLibraryStackTarget(0,3,a,t,32)));
    a=(DMLibraryXY){992,103};raw=(DMLibraryXY){992,94.03};
    t=DMLibraryStackTarget(2,3,a,raw,32);
    assert(close2(t,(DMLibraryXY){1000.97,103}));
    assert(close2(t,DMLibraryStackTarget(2,3,a,t,32)));
    for(int i=0;i<11;i++) {
        if(i>=1&&i<=3) continue;
        assert(isnan(DMLibraryStackTarget(0,i,a,raw,32).x));
        assert(isnan(DMLibraryStackTarget(2,i,a,raw,32).x));
    }
    assert(isnan(DMLibraryStackTarget(1,3,a,raw,32).x));
    a=(DMLibraryXY){1062.10,733.63};raw=(DMLibraryXY){1062.10,725.14};
    t=DMLibraryStackTarget(2,3,a,raw,32);
    assert(close2(t,(DMLibraryXY){1070.59,733.63}));
    a=(DMLibraryXY){957.60,811.42};raw=(DMLibraryXY){947.99,811.42};
    t=DMLibraryStackTarget(0,3,a,raw,32);
    assert(close2(t,(DMLibraryXY){957.60,801.81}));
    assert(isnan(DMLibraryStackTarget(0,3,a,(DMLibraryXY){900,855},32).x));
    printf("PASS %u variable-size static positions, actual opening/closing samples, left and unrelated groups untouched, no double-rotation\n",n);
}
