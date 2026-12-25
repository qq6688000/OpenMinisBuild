#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
int main(void){
 unsigned n=0;
 for(int root=0;root<2;root++)for(int expanded=0;expanded<2;expanded++)
 for(int parent=0;parent<2;parent++)for(int icons=0;icons<2;icons++)
 for(int exact=0;exact<2;exact++)for(int owned=0;owned<2;owned++){
  int a=BFGlassAction(parent,icons,root,expanded,exact,owned);
  if(!parent||icons)assert(a==(owned?BFGlassRestore:BFGlassKeep));
  else if(root&&expanded)assert(a==BFGlassHide); // any intermediate size
  else if(root)assert(a==(owned?BFGlassRestore:BFGlassKeep));
  else if(exact)assert(a==BFGlassHide);
  else assert(a==BFGlassKeep);
  n++;
 }
 for(int original=0;original<=5;original++)for(int verified=0;verified<=1;verified++)for(int root=0;root<=5;root++){
  int o=BFPortraitOrientation(original,verified,root);
  assert(o==(verified&&(root==1||root==2)&&(original==3||original==4)?root:original));n++;
 }
 for(int v=0;v<2;v++)for(unsigned tries=0;tries<4;tries++)for(int overlap=0;overlap<2;overlap++){
  assert(BFPortraitRelayout(v,8,6,overlap,tries)==(v&&tries<2));
  assert(BFPortraitRelayout(v,6,8,overlap,tries)==(v&&tries<2&&overlap));n+=2;
 }
 assert(BFTitleY(384,600)==46);assert(BFTitleY(512,856)==46);
 assert(BFTitleY(384,707.25)==34);
 assert(BFPanel(1024,768).height==707.25&&BFPanel(768,1024).height==856);
 printf("%u verified decoration ownership, portrait orientation and bounded native relayout cases; title raised 10pt\n",n);
}
