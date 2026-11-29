#import <AppKit/AppKit.h>

@class BSPetView;

@interface BSRoaming : NSObject
- (void)tickAt:(NSTimeInterval)now window:(NSWindow *)window view:(BSPetView *)view
      permitted:(BOOL)permitted play:(void (^)(NSString *cue))play;
- (void)reset;
@end
