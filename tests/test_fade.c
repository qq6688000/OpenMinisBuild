#include "../dock/DMLibraryFadeGate.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
  for(int k=0;k<64;k++)
    assert(DMLibraryFadeEligible(k&1,k&2,k&4,k&8,k&16,k&32)==(k==63));
  puts("PASS 64 launchpad-only/native scope gate combinations");
}
