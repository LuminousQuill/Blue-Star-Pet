#import "../ReferenceTether.h"
#import "../PetView.h"
#import "../OrbitShelf.h"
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

@interface BSTestDropView : BSPetView
@end

@implementation BSTestDropView
- (NSInteger)partAtPoint:(NSPoint)point { return 0; }
- (BOOL)heartAtPoint:(NSPoint)point { return NO; }
@end

@interface BSTestFinderDrop : NSObject
@property(nonatomic, strong) NSPasteboard *draggingPasteboard;
@property(nonatomic) NSPoint draggingLocation;
@end

@implementation BSTestFinderDrop
- (id)draggingSource { return nil; }
- (NSInteger)draggingSequenceNumber { return 1; }
- (NSDragOperation)draggingSourceOperationMask { return NSDragOperationCopy | NSDragOperationMove | NSDragOperationGeneric; }
@end

@interface BSTestFinderDropDelegate : NSObject <BSPetViewDelegate>
@property(nonatomic, strong) BSReferenceTether *tether;
@property(nonatomic) NSUInteger drops;
@end

@implementation BSTestFinderDropDelegate
- (void)petMouseDown:(NSEvent *)event { (void)event; }
- (void)petMouseDragged:(NSEvent *)event { (void)event; }
- (void)petMouseUp:(NSEvent *)event { (void)event; }
- (void)petRightMouseDown:(NSEvent *)event { (void)event; }
- (void)petFileHoverChanged:(BOOL)active { (void)active; }
- (BOOL)petOfferFiles:(NSArray<NSURL *> *)urls { (void)urls; return NO; }
- (BOOL)petCanPinURL:(NSURL *)url nearFoot:(NSInteger)foot { return [self.tether canPinURL:url nearFoot:foot]; }
- (BOOL)petPinURL:(NSURL *)url nearFoot:(NSInteger)foot {
    self.drops++;
    return [self.tether openAndPinURL:url nearFoot:foot];
}
@end

static void BSTestDropFromFinder(NSWindow *pet, BSReferenceTether *tether, NSURL *url) {
    BSTestDropView *view = [[BSTestDropView alloc] initWithFrame:pet.contentView.bounds];
    pet.contentView = view;
    view.orbitShelf = [BSOrbitShelf new];
    BSTestFinderDropDelegate *delegate = [BSTestFinderDropDelegate new];
    delegate.tether = tether;
    view.petDelegate = delegate;
    BSTestFinderDrop *finder = [BSTestFinderDrop new];
    finder.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    finder.draggingLocation = [view convertPoint:NSMakePoint(30, 24) toView:nil];
    assert([finder.draggingPasteboard writeObjects:@[url]]);
    id<NSDraggingInfo> drag = (id<NSDraggingInfo>)finder;
    id<NSDraggingDestination> destination = view;
    assert([destination draggingEntered:drag] == NSDragOperationCopy);
    assert([destination prepareForDragOperation:drag]);
    assert([destination performDragOperation:drag] && delegate.drops == 1);
    [finder.draggingPasteboard releaseGlobally];
}
void BSRunTetherChecks(NSURL *temporaryDirectory) {
    NSWindow *pet = [[NSWindow alloc] initWithContentRect:NSMakeRect(160, 320, 160, 160)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    pet.releasedWhenClosed = NO;
    NSMutableIndexSet *grips = [NSMutableIndexSet indexSet];
    NSMutableDictionary<NSNumber *, NSValue *> *anchors = [NSMutableDictionary dictionary];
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
            anchors[@(foot)] = [NSValue valueWithPoint:contact];
        } else if (!progress) {
            [grips removeIndex:foot];
            [anchors removeObjectForKey:@(foot)];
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
        if (i == 0) BSTestDropFromFinder(pet, tether, files[i]);
        else assert([tether openPreviewAndPinURL:files[i] nearFoot:-1]);
        for (NSUInteger wait = 0; tether.count < i + 1 && wait < 100; wait++) BSTestTick(tether, NO);
        assert(grips.count >= previous + 2 && tether.count == i + 1);
        NSWindow *window = BSTestWindow(files[i]);
        assert(window.isVisible && window.level == NSFloatingWindowLevel && (window.styleMask & NSWindowStyleMaskResizable));
    }
    assert(attached == 3 && ![tether canPinURL:files[3] nearFoot:-1]);
    for (NSUInteger i = 0; i < 8; i++) BSTestTick(tether, NO);

    NSWindow *first = BSTestWindow(files[0]);
    NSArray<NSWindow *> *windows = @[first, BSTestWindow(files[1]), BSTestWindow(files[2])];
    NSMutableArray<NSValue *> *starts = [NSMutableArray array];
    for (NSWindow *window in windows) [starts addObject:[NSValue valueWithPoint:window.frame.origin]];
    NSPoint origin = pet.frame.origin;
    [pet setFrameOrigin:NSMakePoint(origin.x + 30, origin.y)];
    BSTestTick(tether, YES);
    for (NSUInteger i = 0; i < windows.count; i++) assert(windows[i].frame.origin.x > starts[i].pointValue.x);
    assert(tether.count == 3);

    // Let the programmatic motion settle before simulating a user drag.
    for (NSUInteger i = 0; i < 12; i++) BSTestTick(tether, NO);
    NSRect resized = first.frame;
    NSPoint contact = anchors[@0].pointValue;
    CGFloat fraction = (contact.y - resized.origin.y) / NSHeight(resized);
    tether.testDown = YES;
    [first setFrame:NSMakeRect(resized.origin.x, resized.origin.y - 35, resized.size.width, resized.size.height + 35) display:NO];
    BSTestTick(tether, NO);
    assert(tether.count == 3 && first.frame.size.height > resized.size.height);
    NSPoint updated = anchors[@0].pointValue;
    assert(fabs(updated.x - NSMinX(first.frame)) < 1.0);
    assert(fabs(updated.y - (NSMinY(first.frame) + fraction * NSHeight(first.frame))) < 1.0);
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
