#import "TSPrefix.h"

static dispatch_queue_t ts_log_queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("twinsplit.log", DISPATCH_QUEUE_SERIAL); });
    return q;
}

static NSString *ts_timestamp(void) {
    static NSDateFormatter *df;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"HH:mm:ss.SSS";
    });
    return [df stringFromDate:[NSDate date]];
}

void TSLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *body = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", ts_timestamp(), body];
    NSLog(@"[TwinSplit] %@", body);

    dispatch_async(ts_log_queue(), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:TS_LOG_DIR]) {
            [fm createDirectoryAtPath:TS_LOG_DIR withIntermediateDirectories:YES attributes:nil error:NULL];
        }
        NSDictionary *attrs = [fm attributesOfItemAtPath:TS_LOG_FILE error:NULL];
        if (attrs && [attrs fileSize] > 400 * 1024) {
            [fm removeItemAtPath:TS_LOG_FILE error:NULL];
        }
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:TS_LOG_FILE];
        if (!fh) {
            [line writeToFile:TS_LOG_FILE atomically:YES encoding:NSUTF8StringEncoding error:NULL];
            return;
        }
        @try {
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        } @catch (__unused NSException *e) {
        }
    });
}

// ---------- 安全模式：连续 3 次异常启动就自动停用，避免 SpringBoard 起不来 ----------
static NSInteger ts_boot_count(void) {
    NSString *s = [NSString stringWithContentsOfFile:TS_BOOTCOUNT encoding:NSUTF8StringEncoding error:NULL];
    return s.integerValue;
}

static void ts_write_count(NSInteger v) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:TS_LOG_DIR]) {
        [fm createDirectoryAtPath:TS_LOG_DIR withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    [[NSString stringWithFormat:@"%ld", (long)v] writeToFile:TS_BOOTCOUNT atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

BOOL TSIsDisabled(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:TS_DISABLED];
}

BOOL TSBootTick(void) {
    NSInteger c = ts_boot_count() + 1;
    ts_write_count(c);
    if (c >= 3) {
        [[NSString stringWithFormat:@"disabled after %ld consecutive starts\n", (long)c]
            writeToFile:TS_DISABLED atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        return NO;
    }
    // 30 秒心跳：活过 30 秒说明这次启动是好的，计数清零
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ts_write_count(0);
    });
    return YES;
}

void TSResetSafeMode(void) {
    [[NSFileManager defaultManager] removeItemAtPath:TS_DISABLED error:NULL];
    ts_write_count(0);
}
