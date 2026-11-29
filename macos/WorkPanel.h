#import <AppKit/AppKit.h>

@interface BSWorkPanel : NSObject
- (instancetype)initWithReadState:(NSDictionary *(^)(void))read
                           action:(void (^)(NSString *action, id value))action;
- (void)showAtScreenPoint:(NSPoint)point;
- (void)close;
@end
