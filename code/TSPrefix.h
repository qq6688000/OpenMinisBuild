// TwinSplit v1.0.0 只读 ABI 探针
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>

#define NS_VERSION "1.0.0"
#define NS_DISABLED "/var/mobile/Library/NewSplit/disabled"
#define NS_LOG "/var/mobile/Library/NewSplit/run.log"

void NSLogMsg(NSString *fmt, ...);
BOOL NSIsDisabled(void);
