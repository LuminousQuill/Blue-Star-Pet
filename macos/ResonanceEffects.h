#import <AppKit/AppKit.h>

@interface BSResonanceEffects : NSObject
@property(nonatomic) BOOL desktopRefractionEnabled;
- (void)emitAt:(NSPoint)screenPoint strength:(CGFloat)strength range:(CGFloat)range;
- (void)windupAt:(NSPoint)screenPoint;
- (void)mealAt:(NSPoint)screenPoint tier:(NSInteger)tier;
- (void)close;
@end
