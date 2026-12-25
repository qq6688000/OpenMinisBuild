#import <roothide.h>
// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_CHINESE_H
#define MSBD_CHINESE_H
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// Strings supplied only to presentation code. No UIKit hooks, preference
// keys, action IDs, app data, or filesystem paths are translated by this API.
static inline NSString *MSBDZH(NSString *text) {
    if (!text.length) return text;
    static NSDictionary<NSString *, NSString *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *host = NSBundle.mainBundle;
        const void *key = (const void *)sel_registerName("msbdZhHansPresentationTable");
        @synchronized (host) {
            table = objc_getAssociatedObject(host, key);
            if (!table) {
                table = [NSDictionary dictionaryWithContentsOfFile:JBROOT_PATH_NSSTRING(@"/usr/lib/MacStatusBarAndDock/zh-Hans.plist")] ?: @{};
                objc_setAssociatedObject(host, key, table, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    });
    return table[text] ?: text;
}
#endif
