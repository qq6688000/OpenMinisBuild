#include <assert.h>
#include "../dock/DMLibraryMatchAxes.h"
int main(void) {
 for(int s=-1;s<=3;s++) for(int x=0;x<2;x++) for(int y=0;y<2;y++){
  DMLibraryMatchAxes r=DMLibraryMatchAxesForClose(s,x,y);
  assert(r.x==((s>=0 && s<=2)?0:x));
  assert(r.y==((s==1||s==2)?0:y));
 }
}
