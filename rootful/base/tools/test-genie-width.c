#include "../statusbar/MSBDGenieGeometry.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

int main(void) {
  const double widths[]={186,360,600,920,1240};
  const double icons[]={0,18,26,34,54,90};
  for (unsigned w=0;w<sizeof(widths)/sizeof(widths[0]);++w)
    for (unsigned k=0;k<sizeof(icons)/sizeof(icons[0]);++k) {
      double m=MSBDGenieMouth(widths[w],icons[k]);
      assert(m>=.022 && m<=.052);
      assert(fabs(MSBDGenieSlimWidth(1,0,m)-m)<1e-12);
      for(int j=0;j<=100;++j) {
        double t=j/100., last=0.;
        for(int i=0;i<=240;++i) {
          double d=i/240., v=MSBDGenieSlimWidth(t,d,m), orig=MSBDGenieRefWidth(t,d);
          assert(v+1e-12>=last && v<=orig+1e-12 && v>0.);
          if(d>=.55 || t==0.) assert(fabs(v-orig)<1e-12);
          last=v;
        }
      }
      assert(MSBDGenieSlimWidth(.55,.30,m) < .90*MSBDGenieRefWidth(.55,.30));
    }
  puts("30 icon/window combinations: monotonic, narrowed lower contour; upper contour invariant");
}
