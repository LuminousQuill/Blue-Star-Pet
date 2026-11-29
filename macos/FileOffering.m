#import "FileOffering.h"
#include <sys/stat.h>

static NSString *const LegacyBatchKey = @"LatestOfferingBatch";
static NSString *const HistoryKey = @"OfferingHistory";

static NSArray<NSNumber *> *FileIdentity(NSString *path)
{
    struct stat fileInfo;
    if (lstat(path.fileSystemRepresentation, &fileInfo) != 0) return nil;
    return @[@(fileInfo.st_dev), @(fileInfo.st_ino),
             @(fileInfo.st_birthtimespec.tv_sec), @(fileInfo.st_birthtimespec.tv_nsec)];
}

@implementation BSFileOffering {
    unsigned long long _lastBytes;
    NSUInteger _lastFileCount;
    NSSet<NSURL *> *_lastTrashedURLs;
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

- (unsigned long long)lastBytes { return _lastBytes; }
- (NSUInteger)lastFileCount { return _lastFileCount; }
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

- (NSUInteger)trashURLs:(NSArray<NSURL *> *)urls errors:(NSMutableArray<NSString *> *)errors
{
    NSFileManager *files = NSFileManager.defaultManager;
    NSMutableArray *history = [self.history mutableCopy];
    NSMutableArray *batch = NSMutableArray.array;
    NSMutableSet *seen = NSMutableSet.set;
    NSMutableSet *successful = NSMutableSet.set;
    _lastBytes = 0;
    _lastFileCount = 0;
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
            Measure(trashed, &_lastBytes, &_lastFileCount);
            continue;
        }
        [errors addObject:path.lastPathComponent];
    }
    _lastTrashedURLs = successful.copy;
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
    return [restored.reverseObjectEnumerator allObjects];
}

- (BOOL)openTrash
{
    NSURL *trash = [NSFileManager.defaultManager URLForDirectory:NSTrashDirectory
        inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:NULL];
    return trash && [NSWorkspace.sharedWorkspace openURL:trash];
}
@end
