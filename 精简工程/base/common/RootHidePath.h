// RootHidePath.h: centralize runtime paths under the active jailbreak root.
#pragma once
#import <Foundation/Foundation.h>
#import <roothide.h>

static inline NSString *MSBDJBR(NSString *path) {
    return path ? jbroot(path) : nil;
}
static inline const char *MSBDJBRC(const char *path) {
    return path ? jbroot(path) : NULL;
}
