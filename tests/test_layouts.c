#include "../dock/DMLibraryStackDirection.h"
#include "../dock/DMLibraryLanding.h"
#include "../dock/DMLibraryMatchAxes.h"
#include <assert.h>
#include <stdio.h>
static int eq(DMLibraryXY a,DMLibraryXY b) {return hypot(a.x-b.x,a.y-b.y)<.011;}
int main(void) {
  unsigned cases=0;
  for(int side=1;side<=2;side++){
    DMLibraryXY m={side==1?32:992,723.50},p={side==1?-38.10:1062.10,733.63};
    DMLibraryXY q={p.x,p.y-8.49};
    assert(eq(DMLibrarySideSourceDelta(side,1024,768,m,p,q,64),(DMLibraryXY){0,0}));
    assert(eq(DMLibrarySideDeltaForLayout(side,0,1024,768,m,p,q,64),(DMLibraryXY){m.x-p.x,m.y-p.y}));
    assert(eq(DMLibrarySideDeltaForLayout(side,1,1024,768,m,p,q,64),(DMLibraryXY){0,0}));
    assert(eq(DMLibrarySideLanding(side,m,p,q,64),(DMLibraryXY){m.x-8.49,m.y}));
    DMLibraryXY target=DMLibraryStackTarget(side,3,p,q,64);
    if(side==2) assert(eq(target,(DMLibraryXY){p.x+8.49,p.y}));
    DMLibraryMatchAxes flags=DMLibraryMatchAxesForClose(side,1,1);
    assert(!flags.x&&!flags.y);
    // Same source and non-screen false targets must not activate.
    assert(eq(DMLibrarySideDeltaForLayout(side,0,1024,768,m,m,m,64),(DMLibraryXY){0,0}));
    assert(eq(DMLibrarySideDeltaForLayout(side,0,1024,768,m,p,(DMLibraryXY){p.x+200,p.y},64),(DMLibraryXY){0,0}));
    cases++;
  }
  DMLibraryXY m={940.75,732.25},p={957.60,811.42},q={947.99,811.42};
  assert(DMLibraryBottomTailSafe(1024,768,m,p,64));
  DMLibraryXY v=DMLibraryStackTarget(0,3,p,q,64);
  assert(eq(v,(DMLibraryXY){957.60,801.81}));
  assert(eq((DMLibraryXY){v.x-16.85,v.y-79.17},(DMLibraryXY){940.75,722.64}));
  assert(!DMLibraryBottomTailSafe(1024,768,(DMLibraryXY){132.75,732.25},p,64));
  assert(!DMLibraryBottomTailSafe(1024,768,m,m,64));
  // Vary device dimensions, actual slot and hidden position. Beside branch
  // remains bit-for-bit identical to the previously tested formula.
  for(int w=640;w<=1540;w+=60)for(int h=500;h<=1100;h+=50)for(int side=1;side<=2;side++){
    DMLibraryXY a={side==1?32:w-32,h*.94},b={side==1?-38:w+38,h*.955};
    DMLibraryXY r={b.x,b.y-8.5};
    assert(eq(DMLibrarySideDeltaForLayout(side,0,w,h,a,b,r,64),(DMLibraryXY){a.x-b.x,a.y-b.y}));
    assert(eq(DMLibrarySideDeltaForLayout(side,1,w,h,a,b,r,64),DMLibrarySideSourceDelta(side,w,h,a,b,r,64)));
    a.y=h*.15;
    assert(eq(DMLibrarySideDeltaForLayout(side,1,w,h,a,b,r,64),DMLibrarySideSourceDelta(side,w,h,a,b,r,64)));
    assert(eq(DMLibrarySideDeltaForLayout(side,0,w,h,a,b,r,64),DMLibrarySideSourceDelta(side,w,h,a,b,r,64)));
    cases++;
  }
  printf("PASS %u side placement regression cases; bottom native match axes retained and rear source normalized\n",cases);
}
