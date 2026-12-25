#include <assert.h>
#include <math.h>
#include <stdio.h>
static double show(double x,double w,double lo,double hi){return fmax(0,fmin(x+w,hi)-fmax(x,lo));}
static int reveal(int valid,int transition,double off,double page,int drag,int decel){return valid&&!transition&&page>0&&isfinite(off)&&(drag||decel||fabs(off-round(off/page)*page)>.5);}
int main(void){
 const double screen=1024,page=932,margin=(screen-page)/2,icon=58;
 unsigned n=0;
 for(unsigned p=0;p<2;p++)for(int col=0;col<8;col++)for(int off=0;off<=932;off++){
  double x=margin+p*page+75+111.5*col-icon/2-off;
  double old=show(x,icon,margin,screen-margin),wide=show(x,icon,0,screen);
  assert(wide+1e-8>=old&&wide<=icon+1e-8);
  if(x>=0&&x+icon<=screen)assert(fabs(wide-icon)<1e-8);
  n++;
 }
 assert(reveal(1,0,37,page,1,0));assert(reveal(1,0,930,page,0,1));
 assert(!reveal(1,0,932,page,0,0));assert(!reveal(1,1,37,page,1,0));assert(!reveal(0,0,37,page,1,0));
 assert(show(12,58,margin,screen-margin)==24&&show(12,58,0,screen)==58);
 printf("%u page positions: screen viewport never trims an on-screen icon; settled and native transition restore clipping\n",n);
}
