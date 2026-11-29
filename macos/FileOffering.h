#import <Cocoa/Cocoa.h>

@interface BSFileOffering : NSObject
@property(nonatomic, readonly) NSUInteger pendingCount;
@property(nonatomic, readonly, copy) NSSet<NSURL *> *lastTrashedURLs;
- (NSUInteger)trashURLs:(NSArray<NSURL *> *)urls errors:(NSMutableArray<NSString *> *)errors;
- (void)measureLastOfferingWithCompletion:(void (^)(unsigned long long bytes, NSUInteger fileCount))completion;
- (NSArray<NSURL *> *)restoreWithErrors:(NSMutableArray<NSString *> *)errors;
- (BOOL)openTrash;
- (void)emptySystemTrashWithCompletion:(void (^)(BOOL emptied, NSString *message))completion;
- (void)startObservingTrashWithHandler:(void (^)(void))handler;
- (void)stopObservingTrash;
@end
