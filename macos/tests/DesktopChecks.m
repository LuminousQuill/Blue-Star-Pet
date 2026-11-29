#import <AppKit/AppKit.h>
#import "PetController.h"
#import "PetView.h"

extern void BSRunShelfChecks(NSURL *directory);
extern void BSRunTetherChecks(NSURL *directory);
extern void BSRunWorkChecks(void);

static void RenderPet(BSPetView *pet, NSURL *directory, NSInteger layout)
{
    pet.legLayout = layout;
    [pet display];
    NSBitmapImageRep *image = [pet bitmapImageRepForCachingDisplayInRect:pet.bounds];
    [pet cacheDisplayInRect:pet.bounds toBitmapImageRep:image];
    NSInteger visible = 0, transparent = 0;
    for (NSInteger x = 0; x < image.pixelsWide; x += 4) {
        for (NSInteger y = 0; y < image.pixelsHigh; y += 4) {
            CGFloat alpha = [[image colorAtX:x y:y] alphaComponent];
            if (alpha > .7) visible++;
            if (alpha < .1) transparent++;
        }
    }
    NSCAssert(visible > 200 && transparent > 200, @"Transparent stage or artwork failed to render");
    NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSString *name = [NSString stringWithFormat:@"layout-%ld.png", (long)layout];
    NSCAssert([png writeToURL:[directory URLByAppendingPathComponent:name] atomically:YES], @"PNG output failed");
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
            [controller applicationDidFinishLaunching:nil];
            BSPetView *pet = [controller valueForKey:@"pet"];
            NSCAssert(pet.window.isVisible, @"Pet panel missing");
            NSCAssert(!pet.window.isOpaque && pet.window.level > NSNormalWindowLevel, @"Not a floating desktop pet");
            RenderPet(pet, directory, 1);
            RenderPet(pet, directory, 2);
            BSRunShelfChecks(directory);
            BSRunTetherChecks(directory);
            BSRunWorkChecks();
            [controller applicationWillTerminate:nil];
            NSLog(@"PASS desktop lifecycle, rendering, file shelf and tether checks");
        } @catch (NSException *exception) {
            NSLog(@"FAIL %@: %@\n%@", exception.name, exception.reason, exception.callStackSymbols);
            return 1;
        }
        return 0;
    }
}
