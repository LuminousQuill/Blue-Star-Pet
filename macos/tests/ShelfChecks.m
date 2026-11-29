#import "../FileOffering.h"
#import "../OrbitShelf.h"
#import "../PetView.h"
#import "../ResonanceEffects.h"
#import <QuartzCore/QuartzCore.h>
#include <sys/stat.h>

@interface BSOrbitShelf (Fixture)
- (void)trace:(NSPoint)point heart:(NSPoint)heart width:(CGFloat)width time:(NSTimeInterval)time;
- (void)resetGesture;
- (NSDragOperation)fileDrag:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart time:(NSTimeInterval)now;
@end

@interface BSResonanceEffects (Fixture)
- (void)tick;
- (void)tickAt:(NSTimeInterval)time;
@end

@interface BSFileOffering (Fixture)
- (void)startObservingTrashAtURL:(NSURL *)url handler:(void (^)(void))handler;
- (void)pollTrash;
- (void)requestFinderEmptyWithCompletion:(void (^)(BOOL, NSString *))completion;
@end

@interface BSTrashObserverFixture : BSFileOffering
@property(nonatomic, strong) NSURL *removeOnConfirmedEmpty;
@end
@implementation BSTrashObserverFixture
- (void)requestFinderEmptyWithCompletion:(void (^)(BOOL, NSString *))completion
{
    NSCAssert([NSFileManager.defaultManager removeItemAtURL:self.removeOnConfirmedEmpty error:NULL],
              @"Cannot simulate confirmed empty using the test fixture");
    [self pollTrash];
    completion(YES, nil);
}
@end

@interface BSShelfDragFixture : NSObject
@property(nonatomic, strong) NSPasteboard *draggingPasteboard;
@property(nonatomic) NSPoint draggingLocation;
@property(nonatomic) NSInteger draggingSequenceNumber;
@end
@implementation BSShelfDragFixture
- (id)draggingSource { return nil; }
- (NSDragOperation)draggingSourceOperationMask { return NSDragOperationEvery; }
@end

@interface BSShelfPetFixture : BSPetView
@end
@implementation BSShelfPetFixture
- (BOOL)heartAtPoint:(NSPoint)point { return NSPointInRect(point, NSMakeRect(140, 140, 80, 80)); }
- (NSInteger)partAtPoint:(NSPoint)point { return point.x < 100 ? 12 : -2; }
@end

static void TraceTurns(BSOrbitShelf *shelf, double duration, double direction, BOOL slip)
{
    for (NSUInteger i = 0; i <= 80; i++) {
        double angle = direction * 4 * M_PI * i / 80;
        double radius = slip && i >= 36 && i < 39 ? 18 : 90;
        [shelf trace:NSMakePoint(radius*cos(angle), radius*sin(angle))
                heart:NSZeroPoint width:360 time:100 + duration*i/80];
    }
}

static NSArray *Identity(NSURL *url)
{
    struct stat entry;
    NSCAssert(lstat(url.fileSystemRepresentation, &entry) == 0, @"Fixture file missing");
    return @[@(entry.st_dev), @(entry.st_ino), @(entry.st_birthtimespec.tv_sec), @(entry.st_birthtimespec.tv_nsec)];
}

static void Write(NSString *value, NSURL *url)
{
    NSCAssert([value writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL], @"Cannot create fixture");
}

static void CheckRestore(NSURL *directory)
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id priorHistory = [defaults objectForKey:@"OfferingHistory"];
    id priorLegacy = [defaults objectForKey:@"LatestOfferingBatch"];
    NSURL *originalA = [directory URLByAppendingPathComponent:@"restore-a.txt"];
    NSURL *originalB = [directory URLByAppendingPathComponent:@"restore-b.txt"];
    NSURL *trashA = [directory URLByAppendingPathComponent:@"trashed-restore-a.txt"];
    NSURL *trashB = [directory URLByAppendingPathComponent:@"trashed-restore-b.txt"];
    Write(@"new occupant", originalA);
    Write(@"original A", trashA);
    Write(@"original B", trashB);
    NSArray *batch = @[
        @{@"original":originalA.path, @"trash":trashA.path, @"identity":Identity(trashA)},
        @{@"original":originalB.path, @"trash":trashB.path, @"identity":Identity(trashB)}
    ];
    [defaults removeObjectForKey:@"OfferingHistory"];
    [defaults setObject:batch forKey:@"LatestOfferingBatch"];
    @try {
        BSFileOffering *offering = [BSFileOffering new];
        NSMutableArray *errors = NSMutableArray.array;
        NSCAssert(offering.pendingCount == 2, @"Legacy batch migration lost entries");
        NSArray<NSURL *> *first = [offering restoreWithErrors:errors];
        NSCAssert(first.count == 1 && [first.firstObject.path isEqual:originalB.path], @"Only the eligible file must be restored");
        NSCAssert(errors.count == 1 && offering.pendingCount == 1, @"Collision should remain tracked");
        NSString *occupied = [NSString stringWithContentsOfURL:originalA encoding:NSUTF8StringEncoding error:NULL];
        NSCAssert([occupied isEqual:@"new occupant"], @"Restore overwrote a replacement");
        NSCAssert([NSFileManager.defaultManager removeItemAtURL:originalA error:NULL], @"Cannot clear temporary collision");
        [errors removeAllObjects];
        NSArray<NSURL *> *retry = [offering restoreWithErrors:errors];
        NSCAssert(retry.count == 1 && [retry.firstObject.path isEqual:originalA.path] &&
                  !errors.count && !offering.pendingCount, @"Restore must succeed after collision removal");
    } @finally {
        if (priorHistory) [defaults setObject:priorHistory forKey:@"OfferingHistory"];
        else [defaults removeObjectForKey:@"OfferingHistory"];
        if (priorLegacy) [defaults setObject:priorLegacy forKey:@"LatestOfferingBatch"];
        else [defaults removeObjectForKey:@"LatestOfferingBatch"];
    }
}

static void CheckSystemTrash(void)
{
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *fixture = [files.homeDirectoryForCurrentUser URLByAppendingPathComponent:
        [@".blue-star-trash-test-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    NSCAssert([files createDirectoryAtURL:fixture withIntermediateDirectories:NO attributes:nil error:NULL],
              @"Cannot create isolated home-directory Trash fixture");
    NSURL *folder = [fixture URLByAppendingPathComponent:@"offering" isDirectory:YES];
    NSURL *target = [fixture URLByAppendingPathComponent:@"target.txt"];
    NSURL *link = [fixture URLByAppendingPathComponent:@"link.txt"];
    NSURL *absent = [fixture URLByAppendingPathComponent:@"missing.txt"];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id priorHistory = [defaults objectForKey:@"OfferingHistory"];
    [defaults setObject:@[] forKey:@"OfferingHistory"];
    BSFileOffering *offering = [BSFileOffering new];
    BOOL wroteCollision = NO;
    @try {
        NSCAssert([files createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:NULL],
                  @"Cannot create offered directory");
        Write(@"12345", [folder URLByAppendingPathComponent:@"a.txt"]);
        Write(@"1234567", [folder URLByAppendingPathComponent:@"b.txt"]);
        Write(@"keep original target", target);
        NSCAssert([files createSymbolicLinkAtPath:link.path withDestinationPath:target.lastPathComponent error:NULL],
                  @"Cannot create fixture symbolic link");
        struct stat linkStat;
        NSCAssert(lstat(link.fileSystemRepresentation, &linkStat) == 0 && S_ISLNK(linkStat.st_mode),
                  @"Fixture is not a symbolic link");
        NSMutableArray<NSString *> *errors = NSMutableArray.array;
        NSUInteger count = [offering trashURLs:@[folder, link, absent] errors:errors];
        NSCAssert(count == 2 && errors.count == 1 && [errors[0] isEqual:absent.lastPathComponent],
                  @"Real Trash unexpectedly failed or moved the missing item: %@", errors);
        NSArray *details = [defaults arrayForKey:@"OfferingHistory"].lastObject;
        for (NSDictionary *entry in details) {
            NSCAssert([files fileExistsAtPath:[entry[@"trash"] stringByDeletingLastPathComponent]],
                      @"No system Trash location for %@", entry);
        }
        struct stat probe;
        NSCAssert(lstat(folder.fileSystemRepresentation, &probe) != 0 &&
                  lstat(link.fileSystemRepresentation, &probe) != 0 && [files fileExistsAtPath:target.path],
                  @"Source removal or symbolic link safety failed");
        __block BOOL measured = NO;
        __block NSUInteger nodeCount = 0;
        __block unsigned long long bytes = 0;
        [offering measureLastOfferingWithCompletion:^(unsigned long long amount, NSUInteger filesCount) {
            measured = YES;
            nodeCount = filesCount;
            bytes = amount;
        }];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8];
        while (!measured && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        NSCAssert(measured && nodeCount == 3 && bytes == 12 + (unsigned long long)linkStat.st_size,
                  @"Wrong recursive measurement (%lu files, %llu bytes)", nodeCount, bytes);
        Write(@"collision", link);
        wroteCollision = YES;
        [errors removeAllObjects];
        NSArray<NSURL *> *first = [offering restoreWithErrors:errors];
        NSCAssert(first.count == 1 && [first.firstObject.path isEqual:folder.path] && errors.count == 1,
                  @"Partial restore should keep only the collision pending: %@", errors);
        NSCAssert([[NSString stringWithContentsOfURL:link encoding:NSUTF8StringEncoding error:NULL] isEqual:@"collision"],
                  @"Restore overwrote fixture collision");
        NSCAssert([files removeItemAtURL:link error:NULL], @"Cannot remove self-created collision");
        wroteCollision = NO;
        [errors removeAllObjects];
        NSArray<NSURL *> *retry = [offering restoreWithErrors:errors];
        NSCAssert(retry.count == 1 && [retry.firstObject.path isEqual:link.path] && !errors.count &&
                  lstat(link.fileSystemRepresentation, &probe) == 0 && S_ISLNK(probe.st_mode) &&
                  [[NSString stringWithContentsOfURL:target encoding:NSUTF8StringEncoding error:NULL]
                      isEqual:@"keep original target"], @"Retry failed to restore the original link or changed its target");
    } @finally {
        if (wroteCollision) [files removeItemAtURL:link error:NULL];
        [offering restoreWithErrors:NSMutableArray.array];
        if (!offering.pendingCount) {
            if (priorHistory) [defaults setObject:priorHistory forKey:@"OfferingHistory"];
            else [defaults removeObjectForKey:@"OfferingHistory"];
            [files removeItemAtURL:fixture error:NULL];
        } else {
            // Preserve the exact fixture destination and tracked Trash identity
            // if the system refuses cleanup, so only these items can be retried.
            if (priorHistory) {
                NSArray *current = [defaults arrayForKey:@"OfferingHistory"];
                [defaults setObject:[priorHistory arrayByAddingObjectsFromArray:current] forKey:@"OfferingHistory"];
            }
            NSLog(@"Fixture Trash recovery still pending in %@", fixture.path);
        }
    }
}

static void CheckTrashObserver(NSURL *directory)
{
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *trash = [directory URLByAppendingPathComponent:@"observer-trash" isDirectory:YES];
    NSCAssert([files createDirectoryAtURL:trash withIntermediateDirectories:NO attributes:nil error:NULL],
              @"Cannot create observation fixture");
    NSURL *item = [trash URLByAppendingPathComponent:@"item.txt"];
    NSURL *restored = [directory URLByAppendingPathComponent:@"observer-restored.txt"];
    BSTrashObserverFixture *offering = [BSTrashObserverFixture new];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id previousHistory = [defaults objectForKey:@"OfferingHistory"];
    @try {
        __block NSUInteger notifications = 0;
        [offering startObservingTrashAtURL:trash handler:^{ notifications++; }];
        [offering pollTrash];
        NSCAssert(!notifications, @"Starting with empty Trash should be quiet");
        Write(@"one", item);
        [offering pollTrash];
        NSCAssert([files removeItemAtURL:item error:NULL], @"Cannot simulate removing fixture");
        [offering pollTrash];
        [offering pollTrash];
        NSCAssert(notifications == 1, @"External nonempty-to-empty transition should notify exactly once");

        Write(@"two", item);
        [offering pollTrash];
        [defaults setObject:@[@[@{@"original":restored.path, @"trash":item.path, @"identity":Identity(item)}]]
                     forKey:@"OfferingHistory"];
        NSArray *recovered = [offering restoreWithErrors:NSMutableArray.array];
        [offering pollTrash];
        NSCAssert(recovered.count == 1 && notifications == 1, @"Application restore produced a duplicate event");

        Write(@"three", item);
        [offering pollTrash];
        offering.removeOnConfirmedEmpty = item;
        [offering emptySystemTrashWithCompletion:^(BOOL emptied, NSString *message) {
            NSCAssert(emptied && !message, @"Simulated confirmation should succeed");
        }];
        [offering pollTrash];
        NSCAssert(notifications == 1, @"Application clear must suppress a duplicate observation");
    } @finally {
        [offering stopObservingTrash];
        if (previousHistory) [defaults setObject:previousHistory forKey:@"OfferingHistory"];
        else [defaults removeObjectForKey:@"OfferingHistory"];
    }
}

static void CheckExport(BSOrbitShelf *shelf, NSURL *directory)
{
    NSURL *a = [directory URLByAppendingPathComponent:@"export-a.txt"];
    NSURL *b = [directory URLByAppendingPathComponent:@"export-b.txt"];
    NSURL *destination = [directory URLByAppendingPathComponent:@"delivered.txt"];
    Write(@"A", a);
    Write(@"B", b);
    [shelf addURLs:@[a, b] direction:1];
    id star = [[shelf valueForKey:@"stars"] firstObject];
    NSDraggingSession *unusedSession = nil;
    NSCAssert([shelf draggingSession:unusedSession sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication] ==
              NSDragOperationMove, @"Outgoing drag must advertise Move exclusively");

    [shelf setValue:star forKey:@"exportStar"];
    [shelf setValue:@[a, b] forKey:@"exportURLs"];
    [shelf draggingSession:unusedSession endedAtPoint:NSZeroPoint operation:NSDragOperationNone];
    NSCAssert([[star valueForKey:@"urls"] count] == 2, @"Canceled drag changed the star");

    NSCAssert([NSFileManager.defaultManager moveItemAtURL:a toURL:destination error:NULL], @"Cannot simulate destination move");
    [shelf setValue:star forKey:@"exportStar"];
    [shelf setValue:@[a, b] forKey:@"exportURLs"];
    [shelf draggingSession:unusedSession endedAtPoint:NSZeroPoint operation:NSDragOperationCopy];
    NSCAssert([[star valueForKey:@"urls"] count] == 2, @"Copy result must not remove any entries");

    [shelf setValue:star forKey:@"exportStar"];
    [shelf setValue:@[a, b] forKey:@"exportURLs"];
    [shelf draggingSession:unusedSession endedAtPoint:NSZeroPoint operation:NSDragOperationMove];
    NSCAssert([[star valueForKey:@"urls"] isEqual:@[b]], @"Only the moved item should leave the star");
}

static void CheckStaging(NSURL *directory)
{
    NSURL *fixture = [directory URLByAppendingPathComponent:@"staged.txt"];
    Write(@"orbit", fixture);
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 360, 360)];
    NSPoint center = NSMakePoint(180, 180);
    BSShelfDragFixture *drag = [BSShelfDragFixture new];
    drag.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    @try {
        NSCAssert([drag.draggingPasteboard writeObjects:@[fixture]], @"Cannot build fixture pasteboard");
        drag.draggingSequenceNumber = 7;
        BSOrbitShelf *shelf = [BSOrbitShelf new];
        id<NSDraggingInfo> info = (id<NSDraggingInfo>)drag;
        for (NSUInteger i = 0; i <= 80; i++) {
            double angle = 4*M_PI*i/80;
            drag.draggingLocation = NSMakePoint(center.x + 90*cos(angle), center.y + 90*sin(angle));
            [shelf fileDrag:info inView:view heart:center time:100.0 + .05*i];
        }
        NSCAssert([[shelf valueForKey:@"stars"] count] == 1, @"Gesture must create a star before button release");
        [shelf dragExited];
        [shelf fileDrag:info inView:view heart:center time:104.3];
        [shelf performFileDrop:info inView:view heart:center];
        NSCAssert([[shelf valueForKey:@"stars"] count] == 1, @"Exit, re-entry and release cannot duplicate a batch");
        NSCAssert([NSFileManager.defaultManager fileExistsAtPath:fixture.path], @"Staging must preserve the original");
    } @finally {
        [drag.draggingPasteboard releaseGlobally];
    }
}

static NSEvent *ReleaseAt(NSPoint p)
{
    return [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0
        timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:0];
}

static void CheckStarDelivery(NSURL *directory)
{
    NSURL *a = [directory URLByAppendingPathComponent:@"star-a.txt"];
    NSURL *b = [directory URLByAppendingPathComponent:@"star-b.txt"];
    BSOrbitShelf *shelf = [BSOrbitShelf new];
    [shelf addURLs:@[a, b] direction:1];
    BSShelfPetFixture *pet = [[BSShelfPetFixture alloc] initWithFrame:NSMakeRect(0, 0, 360, 360)];
    NSPoint heart = NSMakePoint(180, 180);
    id star = [[shelf valueForKey:@"stars"] firstObject];
    shelf.absorb = ^BOOL(NSArray<NSURL *> *urls, NSSet<NSURL *> **successful) {
        NSCAssert(([urls isEqual:@[a, b]]), @"Heart must offer the whole batch");
        *successful = [NSSet setWithObject:a];
        return YES;
    };
    shelf.pinAtFoot = ^BOOL(NSURL *url, NSInteger foot) {
        NSCAssert([url isEqual:b] && foot == 12, @"Foot must receive the remaining URL at the chosen index");
        return YES;
    };
    [shelf setValue:star forKey:@"pressedStar"];
    [shelf setValue:@YES forKey:@"moved"];
    NSCAssert([shelf mouseUp:ReleaseAt(heart) inView:pet heart:heart], @"Heart release should be consumed");
    NSCAssert([[star valueForKey:@"urls"] isEqual:@[b]], @"Failed absorption should leave its item attached");
    [shelf setValue:star forKey:@"pressedStar"];
    [shelf setValue:@YES forKey:@"moved"];
    NSCAssert([shelf mouseUp:ReleaseAt(NSMakePoint(56, 110)) inView:pet heart:heart],
              @"Foot release should be consumed");
    NSCAssert(![[shelf valueForKey:@"stars"] count], @"Successful pin should remove the delivered star");
}

static void CheckResonance(void)
{
    BSResonanceEffects *effects = [BSResonanceEffects new];
    NSScreen *screen = NSScreen.screens.firstObject;
    if (!screen) return;
    NSRect frame = screen.frame;
    NSPoint origin = NSMakePoint(NSMinX(frame) + 20, NSMidY(frame));
    [effects emitAt:origin strength:.32 range:0];
    NSCAssert(![[effects valueForKey:@"panels"] count], @"Range zero must suppress waves");
    [effects emitAt:origin strength:.32 range:1];
    NSPanel *primary = [[effects valueForKey:@"panels"] firstObject];
    NSView *small = primary.contentView;
    NSPoint local = [[small valueForKey:@"center"] pointValue];
    NSPoint observed = [primary convertPointToScreen:[small convertPoint:local toView:nil]];
    CGFloat tolerance = 1.0 / MAX(1, primary.backingScaleFactor);
    NSCAssert(primary.ignoresMouseEvents, @"Overlay intercepted the mouse, panel=%@", primary);
    NSCAssert(NSPointInRect(local, NSInsetRect(small.bounds, -tolerance, -tolerance)),
              @"Origin lies outside the overlay. local=%@ bounds=%@ screen=%@ panelFrame=%@",
              NSStringFromPoint(local), NSStringFromRect(small.bounds), NSStringFromRect(frame), NSStringFromRect(primary.frame));
    NSCAssert(hypot(origin.x-observed.x, origin.y-observed.y) <= tolerance,
              @"Overlay source drifted. expected=%@ observed=%@ panelFrame=%@ scale=%g",
              NSStringFromPoint(origin), NSStringFromPoint(observed), NSStringFromRect(primary.frame), primary.backingScaleFactor);
    NSCAssert(![[small valueForKey:@"reflections"] count], @"Ordinary waves must have a single front");
    CGFloat smallReach = [[small valueForKey:@"radius"] doubleValue];
    [effects close];

    [effects emitAt:origin strength:.9 range:1];
    NSView *grand = [(NSPanel *)[[effects valueForKey:@"panels"] firstObject] contentView];
    NSArray<NSValue *> *mirrors = [grand valueForKey:@"reflections"];
    NSCAssert([[grand valueForKey:@"radius"] doubleValue] > smallReach && mirrors.count,
              @"Grand wave must extend and reflect beyond the ordinary front");
    CGFloat grandLifetime = [[grand valueForKey:@"lifetime"] doubleValue];
    NSTimeInterval born = [[grand valueForKey:@"born"] doubleValue];
    [effects tickAt:born + grandLifetime/2];
    CGFloat progress = [[grand valueForKey:@"progress"] doubleValue];
    NSCAssert(fabs(progress-.5) < .01, @"Clock should advance the front, progress=%g", progress);
    NSWindow *expired = grand.window;
    [effects tickAt:born + grandLifetime + 1];
    NSCAssert(expired && ![[effects valueForKey:@"panels"] containsObject:expired], @"Expired front must be removed");
    [effects close];
    NSCAssert(![[effects valueForKey:@"panels"] count] && ![effects valueForKey:@"timer"], @"Close must remove windows and stop the animation timer");
}

void BSRunShelfChecks(NSURL *temporaryDirectory)
{
    BSOrbitShelf *shelf = [BSOrbitShelf new];
    TraceTurns(shelf, 4.7, 1, YES);
    NSCAssert(shelf.stagingArmed, @"Two clockwise turns with radial slip should arm staging");
    [shelf resetGesture];
    TraceTurns(shelf, 4.5, -1, NO);
    NSCAssert(shelf.stagingArmed, @"Two counterclockwise turns should arm staging");
    [shelf resetGesture];
    TraceTurns(shelf, 8, 1, NO);
    NSCAssert(!shelf.stagingArmed, @"Slow turns should expire from the five-second window");
    CheckExport(shelf, temporaryDirectory);
    CheckRestore(temporaryDirectory);
    CheckSystemTrash();
    CheckTrashObserver(temporaryDirectory);
    CheckStaging(temporaryDirectory);
    CheckStarDelivery(temporaryDirectory);
    CheckResonance();
}
