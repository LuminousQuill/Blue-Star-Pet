#import "../ReferenceTether.h"
#include <assert.h>

@interface BSTestReferenceTether : BSReferenceTether
@property(nonatomic) BOOL testDown;
@property(nonatomic) NSPoint testMouse;
@end

@implementation BSTestReferenceTether
- (BOOL)hasWindowAccess { return NO; }
- (BOOL)mouseDown { return self.testDown; }
- (NSPoint)mouseLocation { return self.testMouse; }
@end

static void BSTestTick(BSTestReferenceTether *tether, BOOL dragging) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    [tether tickWithPetDragging:dragging];
}

static NSWindow *BSTestWindow(NSURL *url) {
    for (NSWindow *window in NSApp.windows) if ([window.title isEqual:url.lastPathComponent]) return window;
    return nil;
}

void BSRunTetherChecks(NSURL *temporaryDirectory) {
    NSWindow *pet = [[NSWindow alloc] initWithContentRect:NSMakeRect(160, 320, 160, 160)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    pet.releasedWhenClosed = NO;
    NSMutableIndexSet *grips = [NSMutableIndexSet indexSet];
    NSMutableArray<NSURL *> *restored = [NSMutableArray array];
    NSMutableArray<NSURL *> *flung = [NSMutableArray array];
    __block NSUInteger attached = 0;

    BSTestReferenceTether *tether = [[BSTestReferenceTether alloc] initWithPetWindow:pet footPoints:^NSArray<NSValue *> *{
        NSMutableArray *feet = [NSMutableArray array];
        NSPoint origin = pet.frame.origin;
        for (NSUInteger i = 0; i < 20; i++) {
            [feet addObject:[NSValue valueWithPoint:NSMakePoint(origin.x + (i / 5) * 42, origin.y + (i % 5) * 25)]];
        }
        return feet;
    } gripChanged:^(NSUInteger foot, CGFloat progress, BOOL bound, NSPoint contact) {
        if (bound) {
            assert(progress == 1 && isfinite(contact.x) && isfinite(contact.y));
            [grips addIndex:foot];
        } else if (!progress) {
            [grips removeIndex:foot];
        }
    } fileDetached:^(NSURL *url, BOOL restoreStar) {
        [restoreStar ? restored : flung addObject:url];
    }];
    tether.fileAttached = ^(NSURL *url) { assert(url.isFileURL); attached++; };

    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (NSUInteger i = 0; i < 4; i++) {
        NSURL *url = [temporaryDirectory URLByAppendingPathComponent:[NSString stringWithFormat:@"tether-%lu.txt", (unsigned long)i]];
        assert([@"A local reference." writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        [files addObject:url];
    }
    for (NSUInteger i = 0; i < 3; i++) {
        NSUInteger previous = grips.count;
        assert([tether openPreviewAndPinURL:files[i] nearFoot:-1]);
        for (NSUInteger wait = 0; tether.count < i + 1 && wait < 100; wait++) BSTestTick(tether, NO);
        assert(grips.count >= previous + 2 && tether.count == i + 1);
        NSWindow *window = BSTestWindow(files[i]);
        assert(window.isVisible && window.level == NSFloatingWindowLevel && (window.styleMask & NSWindowStyleMaskResizable));
    }
    assert(attached == 3 && ![tether canPinURL:files[3] nearFoot:-1]);
    for (NSUInteger i = 0; i < 8; i++) BSTestTick(tether, NO);

    NSWindow *first = BSTestWindow(files[0]);
    NSPoint oldOrigin = first.frame.origin;
    NSPoint origin = pet.frame.origin;
    [pet setFrameOrigin:NSMakePoint(origin.x + 30, origin.y)];
    BSTestTick(tether, YES);
    assert(first.frame.origin.x > oldOrigin.x && tether.count == 3);

    // Let the programmatic motion settle before simulating a user drag.
    for (NSUInteger i = 0; i < 12; i++) BSTestTick(tether, NO);
    NSRect resized = first.frame;
    tether.testDown = YES;
    [first setFrame:NSMakeRect(resized.origin.x, resized.origin.y - 35, resized.size.width, resized.size.height + 35) display:NO];
    BSTestTick(tether, NO);
    assert(tether.count == 3 && first.frame.size.height > resized.size.height);
    tether.testDown = NO;
    for (NSUInteger i = 0; i < 10; i++) BSTestTick(tether, NO);
    NSRect before = first.frame;
    origin = pet.frame.origin;
    tether.testMouse = NSMakePoint(NSMidX(before), NSMaxY(before) - 12);
    BSTestTick(tether, NO);
    tether.testDown = YES;
    [first setFrameOrigin:NSMakePoint(before.origin.x + 18, before.origin.y)];
    tether.testMouse = NSMakePoint(tether.testMouse.x + 18, tether.testMouse.y);
    BSTestTick(tether, NO);
    assert(pet.frame.origin.x > origin.x && tether.count == 3);

    [first setFrameOrigin:NSMakePoint(first.frame.origin.x + 180, first.frame.origin.y)];
    tether.testMouse = NSMakePoint(tether.testMouse.x + 180, tether.testMouse.y);
    BSTestTick(tether, NO);
    assert(tether.count == 2 && flung.count == 1 && restored.count == 0);

    tether.testDown = NO;
    [BSTestWindow(files[1]) miniaturize:nil];
    BSTestTick(tether, NO);
    assert(tether.count == 1 && restored.count == 1);
    [BSTestWindow(files[2]) close];
    BSTestTick(tether, NO);
    assert(tether.count == 0 && restored.count == 2 && grips.count == 0);
    [pet close];
}


