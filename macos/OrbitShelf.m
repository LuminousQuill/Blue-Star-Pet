#import "OrbitShelf.h"
#import "PetView.h"
#import <QuartzCore/QuartzCore.h>
#include <sys/stat.h>
#include <errno.h>

@interface BSOrbitStar : NSObject
@property(nonatomic, copy) NSArray<NSURL *> *urls;
@property(nonatomic, strong) NSColor *ink;
@property(nonatomic) NSTimeInterval born;
@property(nonatomic) NSInteger direction;
@property(nonatomic) NSUInteger ordinal;
@end
@implementation BSOrbitStar
@end

@interface BSOrbitRow : NSTextField
@property(nonatomic, copy) void (^startDrag)(BSOrbitRow *, NSEvent *);
@property(nonatomic, strong) NSMenu *actions;
@end

@implementation BSOrbitRow {
    NSPoint _start;
    BOOL _dragged;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { _start = event.locationInWindow; _dragged = NO; }
- (void)mouseDragged:(NSEvent *)event
{
    if (_dragged || hypot(event.locationInWindow.x - _start.x, event.locationInWindow.y - _start.y) < 5) return;
    _dragged = YES;
    self.startDrag(self, event);
}
- (void)mouseUp:(NSEvent *)event
{
    if (!_dragged) [NSMenu popUpContextMenu:self.actions withEvent:event forView:self];
}
- (NSMenu *)menuForEvent:(NSEvent *)event { return self.actions; }
@end

typedef struct { double time, angle; } BSOrbitSample;
static const NSUInteger PageSize = 9;

static BOOL Missing(NSURL *url)
{
    struct stat entry;
    return lstat(url.fileSystemRepresentation, &entry) != 0 && (errno == ENOENT || errno == ENOTDIR);
}

static BOOL AtHeart(NSView *view, NSPoint point)
{
    return [view isKindOfClass:BSPetView.class] && [(BSPetView *)view heartAtPoint:point];
}

static NSString *StarName(BSOrbitStar *star)
{
    if (star.urls.count == 1) return star.urls.firstObject.lastPathComponent;
    return [NSString stringWithFormat:@"%@ 等 %lu 项", star.urls.firstObject.lastPathComponent,
        (unsigned long)star.urls.count];
}

@implementation BSOrbitShelf {
    NSMutableArray<BSOrbitStar *> *_stars;
    NSUInteger _nextOrdinal, _page;
    BSOrbitStar *_pressedStar, *_exportStar, *_detailStar;
    NSArray<NSURL *> *_exportURLs;
    NSPopover *_details;
    NSPoint _press, _pointer;
    BOOL _moved, _pagePressed, _incoming, _validAngle;
    NSInteger _armedDirection;
    NSInteger _dragSequence;
    double _outsideSince, _lastAngle, _travel, _lastAngleTime;
    NSMutableData *_samples;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _stars = NSMutableArray.array;
        _samples = NSMutableData.data;
        _dragSequence = -1;
    }
    return self;
}

- (void)setSealed:(BOOL)sealed
{
    if (_sealed == sealed) return;
    _sealed = sealed;
    _page = 0;
    [_details close];
}

- (void)addURLs:(NSArray<NSURL *> *)urls direction:(NSInteger)direction
{
    NSMutableOrderedSet<NSURL *> *unique = NSMutableOrderedSet.orderedSet;
    for (NSURL *url in urls) {
        if (!url.isFileURL || (url.host.length && [url.host caseInsensitiveCompare:@"localhost"] != NSOrderedSame) ||
            url.path.length < 2) continue;
        [unique addObject:url];
    }
    if (!unique.count) return;
    BSOrbitStar *star = [BSOrbitStar new];
    star.urls = unique.array;
    star.ordinal = _nextOrdinal++;
    star.direction = direction < 0 ? -1 : 1;
    star.born = CACurrentMediaTime();
    star.ink = [NSColor colorWithHue:fmod(.52 + .381966 * star.ordinal, 1)
        saturation:.52 brightness:1 alpha:1];
    [_stars addObject:star];
    if (self.sealed) _page = (_stars.count - 1) / PageSize;
}

- (void)removeURLs:(NSArray<NSURL *> *)urls fromStar:(BSOrbitStar *)star
{
    NSMutableArray *remaining = [star.urls mutableCopy];
    [remaining removeObjectsInArray:urls];
    star.urls = remaining;
    if (!remaining.count) [_stars removeObjectIdenticalTo:star];
    _page = MIN(_page, _stars.count ? (_stars.count - 1) / PageSize : 0);
}

- (NSPoint)position:(BSOrbitStar *)star index:(NSUInteger)index view:(NSView *)view heart:(NSPoint)heart radius:(CGFloat *)radius
{
    if (star == _pressedStar && _moved) return _pointer;
    if (self.sealed) {
        CGFloat y = NSMaxY(view.bounds) - 29 - (index % PageSize) * 27;
        return NSMakePoint(NSMaxX(view.bounds) - 119 + 16 * sin((index % PageSize) * M_PI / 8), y);
    }
    CGFloat r = 61 + 11 * (index % 9);
    if (radius) *radius = r;
    double a = star.ordinal * 2.399963 + (CACurrentMediaTime() - star.born) * .46 * star.direction;
    return NSMakePoint(heart.x + r*cos(a), heart.y + r*sin(a)*.75);
}

- (NSRect)pageRect:(NSView *)view
{
    return NSMakeRect(NSMaxX(view.bounds) - 108, NSMinY(view.bounds) + 24, 96, 21);
}

- (NSRange)visibleRange
{
    if (!self.sealed) return NSMakeRange(0, _stars.count);
    NSUInteger start = _page * PageSize;
    return NSMakeRange(start, MIN(PageSize, _stars.count - start));
}

- (BSOrbitStar *)starAtPoint:(NSPoint)point view:(NSView *)view heart:(NSPoint)heart
{
    if (AtHeart(view, point)) return nil;
    NSRange range = self.visibleRange;
    for (NSUInteger end = NSMaxRange(range); end > range.location; end--) {
        NSUInteger i = end - 1;
        BSOrbitStar *star = _stars[i];
        NSPoint p = [self position:star index:i view:view heart:heart radius:NULL];
        NSRect target = self.sealed ? NSMakeRect(p.x - 8, p.y - 11, 112, 22)
                                   : NSMakeRect(p.x - 11, p.y - 11, 22, 22);
        if (NSPointInRect(point, target)) return star;
    }
    return nil;
}

- (BOOL)hitAtPoint:(NSPoint)point view:(NSView *)view heart:(NSPoint)heart
{
    return _pressedStar || [self starAtPoint:point view:view heart:heart] ||
        (self.sealed && _stars.count > PageSize && NSPointInRect(point, [self pageRect:view]));
}

- (void)drawInView:(NSView *)view heart:(NSPoint)heart
{
    CGFloat dash[] = {3, 5};
    NSRange visible = self.visibleRange;
    for (NSUInteger i = visible.location; i < NSMaxRange(visible); i++) {
        BSOrbitStar *star = _stars[i];
        if (star == _exportStar) continue;
        CGFloat r = 0;
        NSPoint p = [self position:star index:i view:view heart:heart radius:&r];
        NSBezierPath *track;
        if (self.sealed) {
            track = NSBezierPath.bezierPath;
            NSPoint start = NSMakePoint(heart.x + 36, heart.y);
            [track moveToPoint:start];
            [track curveToPoint:p controlPoint1:NSMakePoint(p.x - 32, start.y)
                   controlPoint2:NSMakePoint(p.x - 48, p.y)];
        } else if (r > 0) {
            track = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(heart.x-r, heart.y-r*.75, r*2, r*1.5)];
        } else {
            track = nil;
        }
        [track setLineDash:dash count:2 phase:i];
        [track setLineWidth:1.15];
        [[star.ink colorWithAlphaComponent:.42] setStroke];
        [track stroke];
        NSGradient *halo = [[NSGradient alloc] initWithStartingColor:[star.ink colorWithAlphaComponent:.7]
            endingColor:[star.ink colorWithAlphaComponent:0]];
        [halo drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x-13,p.y-13,26,26)]
            relativeCenterPosition:NSZeroPoint];
        NSBezierPath *burst = NSBezierPath.bezierPath;
        [burst moveToPoint:NSMakePoint(p.x, p.y+7)];
        [burst lineToPoint:NSMakePoint(p.x+2, p.y+2)];
        [burst lineToPoint:NSMakePoint(p.x+7, p.y)];
        [burst lineToPoint:NSMakePoint(p.x+2, p.y-2)];
        [burst lineToPoint:NSMakePoint(p.x, p.y-7)];
        [burst lineToPoint:NSMakePoint(p.x-2, p.y-2)];
        [burst lineToPoint:NSMakePoint(p.x-7, p.y)];
        [burst lineToPoint:NSMakePoint(p.x-2, p.y+2)];
        [burst closePath];
        [star.ink setFill];
        [burst fill];
        if (self.sealed) {
            NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
            style.lineBreakMode = NSLineBreakByTruncatingTail;
            [StarName(star) drawInRect:NSMakeRect(p.x+10, p.y-8, NSMaxX(view.bounds)-p.x-14, 16)
                withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11],
                                 NSForegroundColorAttributeName:star.ink, NSParagraphStyleAttributeName:style}];
        }
    }
    if (self.sealed && _stars.count > PageSize) {
        [[NSString stringWithFormat:@"下一页  %lu / %lu", _page + 1, (_stars.count + PageSize - 1) / PageSize]
            drawInRect:[self pageRect:view] withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11],
            NSForegroundColorAttributeName:NSColor.whiteColor}];
    }
    if (_incoming) {
        NSString *message = self.sealed ? @"拖至心核松开暂存" : _armedDirection ? @"已暂存文件" :
            AtHeart(view, _pointer) ? @"松开移入废纸篓" : @"五秒内绕心两圈暂存";
        [message drawAtPoint:NSMakePoint(heart.x-48, heart.y+40)
            withAttributes:@{NSFontAttributeName:[NSFont boldSystemFontOfSize:12],
                             NSForegroundColorAttributeName:NSColor.whiteColor}];
    }
}

- (BOOL)mouseDown:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart
{
    _press = [view convertPoint:event.locationInWindow fromView:nil];
    _pressedStar = [self starAtPoint:_press view:view heart:heart];
    _pagePressed = self.sealed && _stars.count > PageSize && NSPointInRect(_press, [self pageRect:view]);
    _moved = NO;
    return _pressedStar || _pagePressed;
}

- (BOOL)mouseDragged:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart
{
    if (!_pressedStar) return _pagePressed || _exportStar;
    _pointer = [view convertPoint:event.locationInWindow fromView:nil];
    _moved |= hypot(_pointer.x - _press.x, _pointer.y - _press.y) >= 5;
    if (_moved && !NSPointInRect(_pointer, NSInsetRect(view.bounds, 5, 5))) {
        BSOrbitStar *star = _pressedStar;
        _pressedStar = nil;
        [self exportURLs:star.urls star:star inView:view event:event];
    }
    view.needsDisplay = YES;
    return YES;
}

- (BOOL)mouseUp:(NSEvent *)event inView:(NSView *)view heart:(NSPoint)heart
{
    NSPoint point = [view convertPoint:event.locationInWindow fromView:nil];
    if (_pagePressed) {
        _pagePressed = NO;
        if (NSPointInRect(point, [self pageRect:view])) {
            _page = (_page + 1) % ((_stars.count + PageSize - 1) / PageSize);
            view.needsDisplay = YES;
        }
        return YES;
    }
    BSOrbitStar *star = _pressedStar;
    _pressedStar = nil;
    if (!star) return NO;
    if (!_moved) {
        [self showDetails:star at:point view:view];
    } else if (!self.sealed && AtHeart(view, point) && self.absorb) {
        NSSet<NSURL *> *successful = nil;
        self.absorb(star.urls, &successful);
        [self removeURLs:successful.allObjects ?: @[] fromStar:star];
    } else if (self.pinAtFoot && star.urls.count == 1 && [view isKindOfClass:BSPetView.class]) {
        NSInteger foot = [(BSPetView *)view partAtPoint:point];
        NSURL *url = star.urls.firstObject;
        if (foot >= 0 && self.pinAtFoot(url, foot)) [self removeURLs:@[url] fromStar:star];
    }
    view.needsDisplay = YES;
    return YES;
}

- (void)exportURLs:(NSArray<NSURL *> *)urls star:(BSOrbitStar *)star inView:(NSView *)view event:(NSEvent *)event
{
    if (_exportStar) return;
    NSMutableArray<NSDraggingItem *> *items = NSMutableArray.array;
    NSMutableArray<NSURL *> *available = NSMutableArray.array;
    NSPoint point = [view convertPoint:event.locationInWindow fromView:nil];
    for (NSURL *url in urls) {
        if (Missing(url)) continue;
        [available addObject:url];
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:url];
        NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:url.path];
        [item setDraggingFrame:NSMakeRect(point.x-16,point.y-16,32,32) contents:icon];
        [items addObject:item];
    }
    if (!items.count) { NSBeep(); return; }
    _exportStar = star;
    _exportURLs = available.copy;
    NSDraggingSession *session = [view beginDraggingSessionWithItems:items event:event source:self];
    session.animatesToStartingPositionsOnCancelOrFail = YES;
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context
{
    return context == NSDraggingContextOutsideApplication ? NSDragOperationMove : NSDragOperationNone;
}

- (BOOL)ignoreModifierKeysForDraggingSession:(NSDraggingSession *)session { return NO; }

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation
{
    // Finder can skip individual items, even when its final operation is Move.
    if (operation == NSDragOperationMove) {
        NSMutableArray *moved = NSMutableArray.array;
        for (NSURL *url in _exportURLs) if (Missing(url)) [moved addObject:url];
        [self removeURLs:moved fromStar:_exportStar];
        if (moved.count && _detailStar == _exportStar) [_details close];
    }
    _exportURLs = nil;
    _exportStar = nil;
}

- (void)showDetails:(BSOrbitStar *)star at:(NSPoint)point view:(NSView *)view
{
    [_details close];
    _details = [NSPopover new];
    _details.behavior = NSPopoverBehaviorTransient;
    _detailStar = star;
    NSViewController *controller = [NSViewController new];
    CGFloat listHeight = MIN(star.urls.count, 9) * 25;
    controller.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 285, listHeight + 76)];
    _details.contentViewController = controller;

    NSTextField *heading = [NSTextField labelWithString:[NSString stringWithFormat:@"暂存文件 · %lu 项",
        (unsigned long)star.urls.count]];
    heading.font = [NSFont boldSystemFontOfSize:14];
    heading.textColor = star.ink;
    heading.frame = NSMakeRect(12, listHeight + 47, 255, 20);
    [controller.view addSubview:heading];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, 37, 265, listHeight)];
    scroll.hasVerticalScroller = star.urls.count > 9;
    NSView *rows = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 245, star.urls.count * 25)];
    scroll.documentView = rows;
    for (NSUInteger i = 0; i < star.urls.count; i++) {
        NSURL *url = star.urls[i];
        BSOrbitRow *row = [[BSOrbitRow alloc] initWithFrame:NSMakeRect(4, (star.urls.count-i-1)*25, 231, 23)];
        row.editable = NO;
        row.selectable = NO;
        row.bordered = NO;
        row.drawsBackground = NO;
        row.stringValue = url.lastPathComponent;
        row.toolTip = url.path;
        row.lineBreakMode = NSLineBreakByTruncatingMiddle;
        row.actions = [NSMenu new];
        [self appendAction:@"打开" selector:@selector(openItem:) object:url menu:row.actions];
        if (self.openAndPin) [self appendAction:@"钉住" selector:@selector(pinItem:) object:url menu:row.actions];
        [self appendAction:@"移动到文件夹…" selector:@selector(moveItems:) object:@[url] menu:row.actions];
        __weak BSOrbitShelf *weakSelf = self;
        row.startDrag = ^(BSOrbitRow *source, NSEvent *event) {
            BSOrbitShelf *shelf = weakSelf;
            [shelf exportURLs:@[url] star:star inView:source event:event];
        };
        [rows addSubview:row];
    }
    [scroll.contentView scrollToPoint:NSMakePoint(0, NSHeight(rows.frame)-listHeight)];
    [scroll reflectScrolledClipView:scroll.contentView];
    [controller.view addSubview:scroll];

    NSButton *move = [NSButton buttonWithTitle:@"移动整批…" target:self action:@selector(moveBatch:)];
    move.frame = NSMakeRect(9, 5, 119, 28);
    [controller.view addSubview:move];
    NSButton *release = [NSButton buttonWithTitle:@"释放" target:self action:@selector(releaseBatch:)];
    release.frame = NSMakeRect(205, 5, 70, 28);
    [controller.view addSubview:release];
    [_details showRelativeToRect:NSMakeRect(point.x, point.y, 1, 1) ofView:view preferredEdge:NSMaxYEdge];
}

- (void)appendAction:(NSString *)title selector:(SEL)selector object:(id)object menu:(NSMenu *)menu
{
    NSMenuItem *item = [menu addItemWithTitle:title action:selector keyEquivalent:@""];
    item.target = self;
    item.representedObject = object;
}

- (void)openItem:(NSMenuItem *)item
{
    if (![NSWorkspace.sharedWorkspace openURL:item.representedObject]) NSBeep();
}

- (void)pinItem:(NSMenuItem *)item
{
    NSURL *url = item.representedObject;
    if (self.openAndPin && self.openAndPin(url)) {
        [self removeURLs:@[url] fromStar:_detailStar];
        [_details close];
    } else {
        NSBeep();
    }
}

- (void)releaseBatch:(id)sender
{
    [self removeURLs:_detailStar.urls fromStar:_detailStar];
    [_details close];
}

- (void)moveBatch:(id)sender { [self moveURLs:_detailStar.urls]; }
- (void)moveItems:(NSMenuItem *)item { [self moveURLs:item.representedObject]; }

- (void)moveURLs:(NSArray<NSURL *> *)urls
{
    BSOrbitStar *star = _detailStar;
    [_details close];
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = YES;
    panel.prompt = @"移动到这里";
    if ([panel runModal] != NSModalResponseOK) return;

    NSMutableArray *moved = NSMutableArray.array;
    NSMutableArray *failed = NSMutableArray.array;
    for (NSURL *source in urls) {
        NSURL *destination = [panel.URL URLByAppendingPathComponent:source.lastPathComponent];
        if ([NSFileManager.defaultManager moveItemAtURL:source toURL:destination error:NULL]) {
            [moved addObject:source];
        } else {
            [failed addObject:source.lastPathComponent];
        }
    }
    [self removeURLs:moved fromStar:star];
    if (failed.count) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"部分文件无法移动";
        alert.informativeText = [failed componentsJoinedByString:@"\n"];
        [alert runModal];
    }
}

- (void)resetGesture
{
    _validAngle = NO;
    _outsideSince = 0;
    _travel = 0;
    _armedDirection = 0;
    _samples.length = 0;
}

- (void)trace:(NSPoint)point heart:(NSPoint)heart width:(CGFloat)width time:(NSTimeInterval)now
{
    if (_armedDirection) return;
    CGFloat dx = point.x - heart.x, dy = point.y - heart.y;
    CGFloat distance = hypot(dx, dy);
    if (distance < width * .08 || distance > width * .78) {
        if (!_outsideSince) _outsideSince = now;
        return;
    }
    CGFloat angle = atan2(dy, dx);
    if (_validAngle) {
        double delta = remainder(angle - _lastAngle, 2*M_PI);
        if ((_outsideSince && now - _outsideSince > .5) ||
            now - _lastAngleTime > .65 || fabs(delta) > .70 * M_PI) {
            [self resetGesture];
        } else {
            _travel += delta;
        }
    }
    _lastAngle = angle;
    _lastAngleTime = now;
    _outsideSince = 0;
    _validAngle = YES;
    const BSOrbitSample *samples = _samples.bytes;
    NSUInteger count = _samples.length / sizeof(BSOrbitSample), expired = 0;
    while (expired < count && now - samples[expired].time > 5) expired++;
    for (NSUInteger i = expired; i < count; i++) {
        double turn = _travel - samples[i].angle;
        if (fabs(turn) >= 3.6 * M_PI) {
            _armedDirection = turn < 0 ? -1 : 1;
            return;
        }
    }
    if (expired) [_samples replaceBytesInRange:NSMakeRange(0, expired * sizeof(BSOrbitSample)) withBytes:NULL length:0];
    BSOrbitSample sample = {now, _travel};
    [_samples appendBytes:&sample length:sizeof sample];
}

- (BOOL)stagingArmed { return _armedDirection != 0; }

- (NSDragOperation)fileDrag:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart
{
    return [self fileDrag:info inView:view heart:heart time:CACurrentMediaTime()];
}

- (NSDragOperation)fileDrag:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart time:(NSTimeInterval)now
{
    NSDictionary *options = @{NSPasteboardURLReadingFileURLsOnlyKey:@YES};
    if (info.draggingSource == self || ![info.draggingPasteboard canReadObjectForClasses:@[NSURL.class] options:options])
        return NSDragOperationNone;
    if (_dragSequence != info.draggingSequenceNumber) {
        [self resetGesture];
        _dragSequence = info.draggingSequenceNumber;
    }
    NSPoint point = [view convertPoint:info.draggingLocation fromView:nil];
    _pointer = point;
    _incoming = YES;
    if (!self.sealed && !_armedDirection) {
        [self trace:point heart:heart width:NSWidth(view.bounds) time:now];
        if (_armedDirection) {
            NSArray<NSURL *> *urls = [info.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:options];
            [self addURLs:urls direction:_armedDirection];
        }
    }
    view.needsDisplay = YES;
    if (_armedDirection) return NSDragOperationNone;
    NSDragOperation allowed = info.draggingSourceOperationMask;
    if (self.sealed && AtHeart(view, point)) {
        if (allowed & NSDragOperationCopy) return NSDragOperationCopy;
        if (allowed & NSDragOperationGeneric) return NSDragOperationGeneric;
    } else if (!self.sealed && AtHeart(view, point) && self.absorb) {
        if (allowed & NSDragOperationMove) return NSDragOperationMove;
        if (allowed & NSDragOperationGeneric) return NSDragOperationGeneric;
    }
    return NSDragOperationNone;
}

- (void)dragExited
{
    _incoming = NO;
    // Finder briefly exits the window when a hand-drawn orbit reaches the edge.
    if (!_outsideSince) _outsideSince = CACurrentMediaTime();
}

- (BOOL)performFileDrop:(id<NSDraggingInfo>)info inView:(NSView *)view heart:(NSPoint)heart
{
    NSDragOperation operation = [self fileDrag:info inView:view heart:heart];
    BOOL store = self.sealed;
    if (_armedDirection) { [self dragExited]; return NO; }
    _incoming = NO;
    _dragSequence = -1;
    [self resetGesture];
    view.needsDisplay = YES;
    if (operation == NSDragOperationNone) return NO;
    NSArray<NSURL *> *urls = [info.draggingPasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    if (!urls.count) return NO;
    if (store) {
        [self addURLs:urls direction:1];
        return YES;
    }
    return self.absorb ? self.absorb(urls, NULL) : NO;
}
@end
