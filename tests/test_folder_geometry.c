#include <assert.h>
#include "../dock/DMFolderGeometry.h"
#include <math.h>
#include <stdio.h>
typedef struct {double x,y;} P;
static P zoom(P source,P pivot,double s){return (P){pivot.x+s*(source.x-pivot.x),pivot.y+s*(source.y-pivot.y)};}
static P map(P q,int side){return side==1?(P){1024-q.y,q.x}:side==2?(P){q.y,q.x}:q;}
static P pivot(P a,P b,double s){return (P){a.x+(a.x-b.x)/(s-1),a.y+(a.y-b.y)/(s-1)};}
static void near(P a,P b){assert(hypot(a.x-b.x,a.y-b.y)<.02);}
int main(void){
 P c={512,384};double s=14.33462084477959;
 P src={522.98684622611961,991.48684622611961};
 P raw={523.81078013125352,1037.0439605451177};
 near(zoom(src,raw,s),c);
 near(map(zoom(src,raw,s),1),(P){640,512});
 near(map(zoom(src,raw,s),2),(P){384,512});
 DFPoint f;assert(DFCorrectPivot((DFPoint){src.x,src.y},(DFPoint){raw.x,raw.y},(DFPoint){512,384},(DFPoint){384,512},s,&f));
 near(map(zoom(src,(P){f.x,f.y},s),1),c);near(map(zoom(src,(P){f.x,f.y},s),2),c);
 assert(!DFCorrectPivot((DFPoint){src.x,src.y},(DFPoint){raw.x,raw.y},(DFPoint){512,384},(DFPoint){512,384},s,&f));
 P bottom={672.22884770346491,732.22884770346491};
 near(zoom(bottom,(P){685.96675415573043,762.08573928258954},12.66326530612245),c);
 // folder1 actual upright wrapper pivot measured on device after relocation.
 P measuredSource[]={ {32.51315377388,522.98684622612},{991.48684622612,522.98684622612} };
 P measuredPivot[]={ {-13.043960545117779,523.81078013125352},{1037.0439605451177,523.81078013125352} };
 for(int j=0;j<2;j++){
  P bad=map(c,j+1),a=measuredSource[j],old=measuredPivot[j];
  near(zoom(a,old,s),bad);
  DFPoint n;
  assert(DFCorrectPivot((DFPoint){a.x,a.y},(DFPoint){old.x,old.y},(DFPoint){bad.x,bad.y},(DFPoint){c.x,c.y},s,&n));
  P newp={n.x,n.y};
  near(zoom(a,newp,1),a);near(zoom(a,newp,s),c);
  for(int k=0;k<=120;k++){
   double t=k/120.0;
   near(zoom(a,newp,1+(s-1)*t),(P){a.x+(c.x-a.x)*t,a.y+(c.y-a.y)*t});
  }
  assert(!DFCorrectPivot((DFPoint){a.x,a.y},n,(DFPoint){bad.x,bad.y},(DFPoint){c.x,c.y},s,&n));
 }
 int n=0;for(int side=1;side<=2;side++)for(int y=30;y<750;y+=15)for(double scale=4;scale<=20;scale+=.5){
  P actual={side==1?32.5:991.5,y};P anchor=pivot(actual,c,scale);near(zoom(actual,anchor,1),actual);near(zoom(actual,anchor,scale),c);n++;
 }
 printf("PASS bottom measured pivot, side measured incorrect target centers, %d upright variable-source zoom round trips\n",n);
}
