#import <AppKit/AppKit.h>

@interface BSOrbitShelf : NSObject <NSDraggingSource>
@property(nonatomic, getter=isSealed) BOOL sealed;
@property(nonatomic, copy) BOOL (^absorb)(NSArray<NSURL *> *urls, NSSet<NSURL *> **successful);
@property(nonatomic, readonly) BOOL stagingArmed;
@property(nonatomic, copy) BOOL (^openAndPin)(NSURL *url);
@property(nonatomic, copy) BOOL (^pinAtFoot)(NSURL *url, NSInteger foot);
- (void)addURLs:(NSArray<NSURL *> *)urls direction:(NSInteger)direction;
- (void)drawInView:(NSView *)view heart:(NSPoint)heart;
- (BOOL)hitAtPoint:(NSPoint)point view:(NSView *)view heart:(NSPoint)heart;
- (BOOL)mouseDown:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart;
- (BOOL)mouseDragged:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart;
- (BOOL)mouseUp:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart;
- (NSDragOperation)fileDrag:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart;
- (void)dragExited;
- (BOOL)performFileDrop:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart;
@end

