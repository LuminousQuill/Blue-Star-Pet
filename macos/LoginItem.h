#import <Foundation/Foundation.h>

@interface BSLoginItem : NSObject
+ (BOOL)isEnabled;
+ (BOOL)setEnabled:(BOOL)enabled error:(NSError **)error;
@end
