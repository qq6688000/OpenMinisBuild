#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
int main(void){
 assert(BF21TitleY(512,856,768,1024)==76);
 assert(BF21TitleY(384,600,1024,768)==46);
 unsigned n=0;
 for(int orig=0;orig<2;orig++)for(int verified=0;verified<2;verified++)
 for(int content=0;content<2;content++)for(int prot=0;prot<2;prot++)
 for(int moving=0;moving<2;moving++)for(int editing=0;editing<2;editing++){
   int r=BF21GapAdmission(orig,verified,content,prot,moving,editing);
   assert(r==(orig||(verified&&content&&!prot&&!moving&&!editing)));
   ++n;
 }
 printf("%u native gesture admission states and portrait-only title confirmed\n",n);
}
