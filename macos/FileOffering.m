#import "FileOffering.h"
#include <sys/stat.h>
#include <dirent.h>
#include <errno.h>
#include <string.h>

static NSString *const LegacyBatchKey = @"LatestOfferingBatch";
static NSString *const HistoryKey = @"OfferingHistory";

typedef NS_ENUM(NSInteger, BSTrashState) {
    BSTrashUnknown, BSTrashEmpty, BSTrashHasItems
};

static BSTrashState ReadTrashState(NSURL *url)
{
    DIR *directory = url ? opendir(url.fileSystemRepresentation) : NULL;
    if (!directory) return BSTrashUnknown;
    BSTrashState result = BSTrashEmpty;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(directory);
        if (!entry) {
            if (errno) result = BSTrashUnknown;
            break;
        }
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..") ||
            !strcmp(entry->d_name, ".DS_Store")) continue;
        result = BSTrashHasItems;
        break;
    }
    closedir(directory);
    return result;
}

static NSArray<NSNumber *> *FileIdentity(NSString *path)
{
    struct stat fileInfo;
    if (lstat(path.fileSystemRepresentation, &fileInfo) != 0) return nil;
    return @[@(fileInfo.st_dev), @(fileInfo.st_ino),
             @(fileInfo.st_birthtimespec.tv_sec), @(fileInfo.st_birthtimespec.tv_nsec)];
}

@implementation BSFileOffering {
    NSSet<NSURL *> *_lastTrashedURLs;
    NSArray<NSURL *> *_lastTrashLocations;
    NSURL *_observedTrash;
    NSTimer *_trashTimer;
    void (^_trashHandler)(void);
    BSTrashState _trashState;
    BOOL _emptyingTrash;
}

- (void)dealloc { [_trashTimer invalidate]; }

- (void)startObservingTrashWithHandler:(void (^)(void))handler
{
    NSURL *trash = [NSFileManager.defaultManager URLForDirectory:NSTrashDirectory
        inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:NULL];
    [self startObservingTrashAtURL:trash handler:handler];
}

- (void)startObservingTrashAtURL:(NSURL *)url handler:(void (^)(void))handler
{
    [self stopObservingTrash];
    if (!url || !handler) return;
    _observedTrash = url;
    _trashHandler = [handler copy];
    _trashState = ReadTrashState(url);
    __weak BSFileOffering *weakSelf = self;
    _trashTimer = [NSTimer timerWithTimeInterval:4 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf pollTrash];
    }];
    _trashTimer.tolerance = 1;
    [[NSRunLoop mainRunLoop] addTimer:_trashTimer forMode:NSRunLoopCommonModes];
}

- (void)stopObservingTrash
{
    [_trashTimer invalidate];
    _trashTimer = nil;
    _observedTrash = nil;
    _trashHandler = nil;
    _trashState = BSTrashUnknown;
}

- (void)pollTrash
{
    if (!_trashHandler || _emptyingTrash) return;
    BSTrashState previous = _trashState;
    _trashState = ReadTrashState(_observedTrash);
    if (previous == BSTrashHasItems && _trashState == BSTrashEmpty) _trashHandler();
}

- (void)resetObservedTrash
{
    if (_trashHandler) _trashState = ReadTrashState(_observedTrash);
}

- (NSArray<NSArray<NSDictionary *> *> *)history
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *history = [defaults arrayForKey:HistoryKey];
    if (history) return history;
    NSArray *legacy = [defaults arrayForKey:LegacyBatchKey];
    return legacy.count ? @[legacy] : @[];
}

- (NSUInteger)pendingCount
{
    return self.history.lastObject.count;
}

- (NSSet<NSURL *> *)lastTrashedURLs { return _lastTrashedURLs ?: NSSet.set; }

static void Measure(NSURL *url, unsigned long long *bytes, NSUInteger *count)
{
    struct stat entry;
    if (lstat(url.fileSystemRepresentation, &entry) != 0) return;
    if (!S_ISDIR(entry.st_mode)) {
        *bytes += (unsigned long long)entry.st_size;
        (*count)++;
        return;
    }
    NSUInteger before = *count;
    for (NSURL *child in [NSFileManager.defaultManager enumeratorAtURL:url
              includingPropertiesForKeys:nil options:0 errorHandler:nil]) {
        if (lstat(child.fileSystemRepresentation, &entry) == 0 && !S_ISDIR(entry.st_mode)) {
            *bytes += (unsigned long long)entry.st_size;
            (*count)++;
        }
    }
    if (*count == before) (*count)++;
}

- (void)measureLastOfferingWithCompletion:(void (^)(unsigned long long, NSUInteger))completion
{
    NSArray<NSURL *> *locations = _lastTrashLocations;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        unsigned long long bytes = 0;
        NSUInteger count = 0;
        for (NSURL *url in locations) Measure(url, &bytes, &count);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(bytes, count); });
    });
}

- (NSUInteger)trashURLs:(NSArray<NSURL *> *)urls errors:(NSMutableArray<NSString *> *)errors
{
    NSFileManager *files = NSFileManager.defaultManager;
    NSMutableArray *history = [self.history mutableCopy];
    NSMutableArray *batch = NSMutableArray.array;
    NSMutableSet *seen = NSMutableSet.set;
    NSMutableSet *successful = NSMutableSet.set;
    NSMutableArray<NSURL *> *locations = NSMutableArray.array;
    for (NSURL *item in urls) {
        if (!item.isFileURL || (item.host.length > 0 &&
            [item.host caseInsensitiveCompare:@"localhost"] != NSOrderedSame)) continue;
        NSURL *original = item.filePathURL;
        NSString *path = original.path;
        if (path.length < 2 || [seen containsObject:path]) continue;
        [seen addObject:path];
        NSNumber *local = nil;
        NSNumber *volume = nil;
        // Resolve only the parent so a dropped symlink is moved as an entry.
        NSURL *parent = original.URLByDeletingLastPathComponent.URLByResolvingSymlinksInPath;
        NSArray<NSString *> *components = parent.path.pathComponents;
        NSArray *originalIdentity = FileIdentity(path);
        BOOL valid = [parent getResourceValue:&local forKey:NSURLVolumeIsLocalKey error:NULL] &&
                     [original getResourceValue:&volume forKey:NSURLIsVolumeKey error:NULL] &&
                     local.boolValue && !volume.boolValue && originalIdentity &&
                     ![components containsObject:@".Trash"] &&
                     ![components containsObject:@".Trashes"] &&
                     ![path.lastPathComponent isEqualToString:@".Trash"] &&
                     ![path.lastPathComponent isEqualToString:@".Trashes"];
        if (!valid) {
            [errors addObject:path.lastPathComponent];
            continue;
        }

        NSURL *trashed = nil;
        if ([files trashItemAtURL:original resultingItemURL:&trashed error:NULL] && trashed.isFileURL) {
            NSArray *identity = FileIdentity(trashed.path) ?: originalIdentity;
            [batch addObject:@{@"original":path, @"trash":trashed.path, @"identity":identity}];
            if (batch.count == 1) [history addObject:batch];
            [NSUserDefaults.standardUserDefaults setObject:history forKey:HistoryKey];
            [successful addObject:item];
            [locations addObject:trashed];
            continue;
        }
        [errors addObject:path.lastPathComponent];
    }
    _lastTrashedURLs = successful.copy;
    _lastTrashLocations = locations.copy;
    if (successful.count) [self resetObservedTrash];
    return batch.count;
}

- (NSArray<NSURL *> *)restoreWithErrors:(NSMutableArray<NSString *> *)errors
{
    NSFileManager *files = NSFileManager.defaultManager;
    NSMutableArray *history = [self.history mutableCopy];
    NSMutableArray *pending = [history.lastObject mutableCopy];
    NSMutableArray<NSURL *> *restored = NSMutableArray.array;
    if (!pending.count) return restored;
    [history removeLastObject];
    for (NSDictionary *entry in [pending.reverseObjectEnumerator allObjects]) {
        NSString *original = entry[@"original"];
        NSString *trashed = entry[@"trash"];
        NSArray *identity = FileIdentity(trashed);
        if (![identity isEqual:entry[@"identity"]]) {
            [errors addObject:original.lastPathComponent];
            continue;
        }
        if (!FileIdentity(original) &&
            [files moveItemAtURL:[NSURL fileURLWithPath:trashed]
                          toURL:[NSURL fileURLWithPath:original] error:NULL]) {
            [pending removeObject:entry];
            [restored addObject:[NSURL fileURLWithPath:original]];
            NSArray *remaining = pending.count ? [history arrayByAddingObject:pending] : history;
            [NSUserDefaults.standardUserDefaults setObject:remaining forKey:HistoryKey];
        } else {
            [errors addObject:original.lastPathComponent];
        }
    }
    if (restored.count) [self resetObservedTrash];
    return [restored.reverseObjectEnumerator allObjects];
}

- (BOOL)openTrash
{
    NSURL *trash = [NSFileManager.defaultManager URLForDirectory:NSTrashDirectory
        inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:NULL];
    return trash && [NSWorkspace.sharedWorkspace openURL:trash];
}

static NSNumber *AskFinder(NSString *command, NSDictionary **error)
{
    NSString *source = [NSString stringWithFormat:@"tell application \"Finder\"\n%@\nend tell", command];
    NSAppleScript *script = [[NSAppleScript alloc] initWithSource:source];
    NSAppleEventDescriptor *result = [script executeAndReturnError:error];
    return result ? @(result.int32Value) : nil;
}

- (void)emptySystemTrashWithCompletion:(void (^)(BOOL, NSString *))completion
{
    if (_emptyingTrash) return;
    _emptyingTrash = YES;
    [self requestFinderEmptyWithCompletion:^(BOOL emptied, NSString *message) {
        [self resetObservedTrash];
        self->_emptyingTrash = NO;
        completion(emptied, message);
    }];
}

- (void)requestFinderEmptyWithCompletion:(void (^)(BOOL, NSString *))completion
{
    NSDictionary *scriptError = nil;
    NSNumber *count = AskFinder(@"return count of items of trash", &scriptError);
    if (count && !count.integerValue) {
        [NSUserDefaults.standardUserDefaults setObject:@[] forKey:HistoryKey];
        completion(NO, nil);
        return;
    }
    if (count) {
        NSAlert *confirm = [NSAlert new];
        confirm.alertStyle = NSAlertStyleWarning;
        confirm.messageText = @"清空废纸篓？";
        confirm.informativeText = @"Finder 将永久删除废纸篓中的所有项目，包括由其他应用移入的文件。";
        [confirm addButtonWithTitle:@"取消"];
        [confirm addButtonWithTitle:@"清空废纸篓"];
        [NSApp activateIgnoringOtherApps:YES];
        if ([confirm runModal] != NSAlertSecondButtonReturn) { completion(NO, nil); return; }
        // The confirmation dialog can be open while Finder's Trash changes.
        // Sample again in the same command that performs the confirmed action.
        NSNumber *removed = AskFinder(@"set beforeCount to count of items of trash\n"
            @"if beforeCount is 0 then return 0\n"
            @"empty trash\n"
            @"if (count of items of trash) is 0 then return beforeCount\n"
            @"return -1", &scriptError);
        if (removed && removed.integerValue >= 0) {
            [NSUserDefaults.standardUserDefaults setObject:@[] forKey:HistoryKey];
            completion(removed.integerValue > 0, nil);
            return;
        }
        if ([scriptError[NSAppleScriptErrorNumber] integerValue] == -128) {
            completion(NO, nil);
            return;
        }
    }
    NSAlert *fallback = [NSAlert new];
    fallback.messageText = @"Finder 未确认废纸篓已清空";
    fallback.informativeText = @"可以打开系统废纸篓，在 Finder 中完成操作。";
    [fallback addButtonWithTitle:@"打开废纸篓"];
    [fallback addButtonWithTitle:@"取消"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([fallback runModal] == NSAlertFirstButtonReturn && ![self openTrash]) {
        completion(NO, @"无法打开系统废纸篓");
        return;
    }
    completion(NO, @"Finder 未确认废纸篓已清空");
}
@end
