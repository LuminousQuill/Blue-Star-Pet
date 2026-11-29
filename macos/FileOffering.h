#import <Cocoa/Cocoa.h>

@interface BSFileOffering : NSObject
@property(nonatomic, readonly) NSUInteger pendingCount;
@property(nonatomic, readonly) unsigned long long lastBytes;
@property(nonatomic, readonly) NSUInteger lastFileCount;
@property(nonatomic, readonly, copy) NSSet<NSURL *> *lastTrashedURLs;
- (NSUInteger)trashURLs:(NSArray<NSURL *> *)urls errors:(NSMutableArray<NSString *> *)errors;
- (NSArray<NSURL *> *)restoreWithErrors:(NSMutableArray<NSString *> *)errors;
- (BOOL)openTrash;
@end
