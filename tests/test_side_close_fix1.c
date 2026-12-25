#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMFolderSideCloseRule.h"
int main(void){
 BFSCFacts a={.side=1,.lastSide=1,.closing=1,.sameFolder=1,.priorOpen=1,.sameBounds=1,.nativeContainer=1,.screenBasis=1,.hasClip=1,.identitySublayers=1,
 .x=15.436336348242001,.oldX=15.436336348242001,.y=96.010126699804061,.oldY=96.010126699804076,.ax=.015074547215080079,.oldAX=.015074537215080079,
 .ay=.12501318580703655,.oldAY=.12501318580703655,.cx=512,.oldCX=512,.cy=384,.oldCY=384};
 assert(BFSCNativeClose(a));
 a.side=a.lastSide=2;a.x=a.oldX=1008.5636636517579;a.ax=a.oldAX=.98492545278491983;assert(BFSCNativeClose(a));
 BFSCFacts f=a;f.side=0;assert(!BFSCNativeClose(f));
 f=a;f.lastSide=1;assert(!BFSCNativeClose(f));
 f=a;f.closing=false;assert(!BFSCNativeClose(f));
 f=a;f.sameFolder=false;assert(!BFSCNativeClose(f));
 f=a;f.priorOpen=false;assert(!BFSCNativeClose(f));
 f=a;f.sameBounds=false;assert(!BFSCNativeClose(f));
 f=a;f.nativeContainer=false;assert(!BFSCNativeClose(f));
 f=a;f.screenBasis=false;assert(!BFSCNativeClose(f));
 f=a;f.hasClip=false;assert(!BFSCNativeClose(f));
 f=a;f.identitySublayers=false;assert(!BFSCNativeClose(f));
 f=a;f.x+=.06;assert(!BFSCNativeClose(f));
 f=a;f.ay+=.001;assert(!BFSCNativeClose(f));
 f=a;f.cx+=.1;assert(!BFSCNativeClose(f));
 f=a;f.x=NAN;assert(!BFSCNativeClose(f));
 assert(BFSCScaleMatch(24.64089574989054,18.69879132951726,24.64089574989054,18.69879132951726));
 assert(!BFSCScaleMatch(24.64089574989054,18.6,24.64089574989054,18.69879132951726));
 puts("17 side-close guard cases passed");
}
