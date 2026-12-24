#include "FBPolicy.h"
#include <stdio.h>
#include <limits.h>
static unsigned checks;
#define TEST(x) do { if (!(x)) { fprintf(stderr, "FAILED: %s\n", #x); return 1; } checks++; } while (0)
int main(void) {
    // hook 位唯一性
    TEST((FB_H_INIT & FB_H_NOMINAL) == 0);
    TEST((FB_H_ALL_HOOKS & FB_H_CLASSES) == 0);
    unsigned acc = 0;
    for (int b = 0; b < 16; ++b) { unsigned v = FB_H_ALL_HOOKS & (1u << b); if (v) { TEST((acc & v) == 0); acc |= v; } }

    FBLiftState s = {0};
    int m = 0;

    // 关闭状态：原样放行，基准不更新
    s.enabled = 0; m = 0;
    TEST(FBLift(&s, 8000, &m) == 8000); TEST(m == 0);
    // 没见过值：原样放行，绝不编
    s.enabled = 1; m = 0;
    TEST(FBLift(&s, 8000, &m) == 8000); TEST(m == 8000);
    // 第一次大值：建立基准
    m = 0;
    TEST(FBLift(&s, 20000, &m) == 20000); TEST(m == 20000);
    // 降频请求：顶回基准（解除降频的实际动作）
    TEST(FBLift(&s, 12000, &m) == 20000); TEST(m == 20000);
    TEST(FBLift(&s, 8000, &m) == 20000); TEST(m == 20000);
    // 幂等：等于基准
    TEST(FBLift(&s, 20000, &m) == 20000); TEST(m == 20000);
    // 更高值：刷新基准
    TEST(FBLift(&s, 22000, &m) == 22000); TEST(m == 22000);
    // 非正数：不当基准，原样放行
    TEST(FBLift(&s, 0, &m) == 0); TEST(m == 22000);
    TEST(FBLift(&s, -5, &m) == -5); TEST(m == 22000);
    // NULL 参数
    TEST(FBLift(NULL, 100, &m) == 100);
    TEST(FBLift(&s, 100, NULL) == 100);

    // 解除判定
    TEST(!FBSawThermalClass(0));
    TEST(FBSawThermalClass(FB_H_CLASSPROD));
    TEST(FBSawThermalClass(FB_H_CLASSMIT));
    TEST(FBSawThermalClass(FB_H_CLASSPROD | FB_H_CLASSMIT));
    TEST(!FBNominalActive(FB_H_CLASSPROD));
    TEST(FBNominalActive(FB_H_NOMINAL));
    TEST(FBUnthrottled(FB_H_CLASSPROD | FB_H_CLASSMIT | FB_H_NOMINAL));
    TEST(!FBUnthrottled(FB_H_CLASSPROD | FB_H_CLASSMIT));
    TEST(!FBUnthrottled(FB_H_NOMINAL));

    printf("PASS %u policy checks\n", checks);
    return 0;
}
