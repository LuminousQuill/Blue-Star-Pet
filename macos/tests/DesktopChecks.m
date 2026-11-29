#import <AppKit/AppKit.h>
#import "PetController.h"
#import "PetView.h"
#import "OrbitShelf.h"

extern void BSRunShelfChecks(NSURL *directory);
extern void BSRunTetherChecks(NSURL *directory);
extern void BSRunWorkChecks(void);

@interface BSPetController (Checks)
- (void)performCommand:(NSString *)action value:(id)value;
- (NSDictionary *)commandState;
@end

static void RunFor(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.025]];
}

static void RenderPet(BSPetView *pet, NSURL *directory, NSInteger layout)
{
    pet.legLayout = layout;
    [pet display];
    NSBitmapImageRep *image = [pet bitmapImageRepForCachingDisplayInRect:pet.bounds];
    [pet cacheDisplayInRect:pet.bounds toBitmapImageRep:image];
    NSString *name = [NSString stringWithFormat:@"layout-%ld.png", (long)layout];
    NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSCAssert([png writeToURL:[directory URLByAppendingPathComponent:name] atomically:YES], @"PNG output failed");
    NSString *evidence = NSProcessInfo.processInfo.environment[@"BS_RENDER_EVIDENCE"];
    if (evidence) [png writeToFile:[evidence stringByAppendingPathComponent:name] atomically:YES];
    NSInteger visible = 0, transparent = 0;
    for (NSInteger x = 0; x < image.pixelsWide; x += 4) {
        for (NSInteger y = 0; y < image.pixelsHigh; y += 4) {
            CGFloat alpha = [[image colorAtX:x y:y] alphaComponent];
            if (alpha > .7) visible++;
            if (alpha < .1) transparent++;
        }
    }
    NSLog(@"Layout %ld size %ld × %ld sampled %ld visible, %ld clear", (long)layout,
          (long)image.pixelsWide, (long)image.pixelsHigh, (long)visible, (long)transparent);
    NSCAssert(visible > 200 && transparent > 200, @"Transparent stage or artwork failed to render");
    NSCAssert([pet partAtPoint:pet.heartCenter] == -1, @"Heart hit test");
    NSCAssert([pet partAtPoint:NSMakePoint(1, 1)] == -2, @"Transparent corner hit test");
    NSCAssert(pet.activeFeet.count == 26, @"Missing legs");
    for (NSNumber *index in pet.activeFeet) {
        NSPoint toe = [pet footTip:index.integerValue];
        NSCAssert(isfinite(toe.x) && isfinite(toe.y), @"Invalid foot coordinate");
    }
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc != 2) return 2;
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app finishLaunching];
        NSURL *directory = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        @try {
            // Exercise production startup and resources from an isolated copy of the app bundle.
            BSPetController *controller = [BSPetController new];
            [controller applicationDidFinishLaunching:[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:app]];
            BSPetView *pet = [controller valueForKey:@"pet"];
            NSCAssert(pet.window.isVisible, @"Pet panel missing");
            NSCAssert(!pet.window.isOpaque && pet.window.level > NSNormalWindowLevel, @"Not a floating desktop pet");
            RunFor(1.65);
            RenderPet(pet, directory, 1);
            RenderPet(pet, directory, 2);
            [controller performCommand:@"strike" value:nil];
            NSCAssert(pet.pressured && pet.orbitShelf.sealed, @"Repression failed to seal the shelf");
            [controller performCommand:@"strike" value:nil];
            NSCAssert(!pet.pressured && !pet.orbitShelf.sealed, @"Unseal");
            [controller performCommand:@"theme" value:@1];
            [controller performCommand:@"wave" value:@137];
            [controller performCommand:@"size" value:@75];
            NSCAssert(pet.starryCore && [controller.commandState[@"wave"] integerValue] == 137, @"Live settings");
            NSCAssert(fabs(pet.window.frame.size.width - 270) < 1, @"Window size");
            [controller performCommand:@"insightStart" value:@1];
            NSCAssert(pet.insightActive, @"Countdown did not start");
            RunFor(1.8);
            NSCAssert(!pet.insightActive && [controller.commandState[@"insightRemaining"] integerValue] == 0, @"Countdown did not finish");
            BSRunShelfChecks(directory);
            BSRunTetherChecks(directory);
            BSRunWorkChecks();
            [controller applicationWillTerminate:[NSNotification notificationWithName:NSApplicationWillTerminateNotification object:app]];
            NSLog(@"PASS desktop lifecycle, rendering, file shelf and tether checks");
        } @catch (NSException *exception) {
            NSLog(@"FAIL %@: %@\n%@", exception.name, exception.reason, exception.callStackSymbols);
            return 1;
        }
        return 0;
    }
}
