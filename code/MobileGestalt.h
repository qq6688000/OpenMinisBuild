#ifndef STAGEPAD_MOBILEGESTALT_H
#define STAGEPAD_MOBILEGESTALT_H
#include <CoreFoundation/CoreFoundation.h>
#ifdef __cplusplus
extern "C" {
#endif
bool MGGetBoolAnswer(CFStringRef property);
CFTypeRef MGCopyAnswer(CFStringRef property, CFDictionaryRef options);
CFTypeRef MGCopyAnswerWithError(CFStringRef property, CFDictionaryRef options, int *error);
#ifdef __cplusplus
}
#endif
#endif
