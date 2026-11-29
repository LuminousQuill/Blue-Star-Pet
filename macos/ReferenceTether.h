#import <AppKit/AppKit.h>

@interface BSReferenceTether : NSObject
@property(nonatomic, readonly) NSUInteger count;
@property(nonatomic, copy) void (^fileAttached)(NSURL *url);
@property(nonatomic, copy) void (^previewFailed)(NSURL *url, NSString *message);
- (instancetype)initWithPetWindow:(NSWindow *)window
                       footPoints:(NSArray<NSValue *> *(^)(void))footPoints
                       gripChanged:(void (^)(NSUInteger foot, CGFloat progress, BOOL attached, NSPoint globalContact))gripChanged
                       fileDetached:(void (^)(NSURL *url, BOOL restoreStar))fileDetached;
- (void)tickWithPetDragging:(BOOL)dragging;
- (void)requestWindowAccess;
- (BOOL)canPinURL:(NSURL *)url nearFoot:(NSInteger)foot;
- (BOOL)openAndPinURL:(NSURL *)url nearFoot:(NSInteger)foot;
- (BOOL)openPreviewAndPinURL:(NSURL *)url nearFoot:(NSInteger)foot;
- (void)raiseReferences;
- (void)detachAll;
@end
