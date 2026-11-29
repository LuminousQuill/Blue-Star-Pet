#import "ReferenceTether.h"
#import "ReferenceGeometry.h"
#import <ApplicationServices/ApplicationServices.h>
#import <AVKit/AVKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>

static const NSUInteger BSLimit = 3;
static const CGFloat BSCatchDistance = 13;

static id BSAttribute(AXUIElementRef element, CFStringRef key) {
    CFTypeRef value = NULL;
    if (!element || AXUIElementCopyAttributeValue(element, key, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static NSArray *BSWindows(pid_t pid) {
    if (pid <= 0 || pid == NSProcessInfo.processInfo.processIdentifier) return @[];
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app, 0.12);
    NSArray *windows = BSAttribute(app, kAXWindowsAttribute);
    CFRelease(app);
    return windows ?: @[];
}

static CGFloat BSDesktopTop(void) {
    return NSMaxY(NSScreen.screens.firstObject.frame);
}

static NSRect BSWindowSnapshot(AXUIElementRef element, BOOL *miniaturized, id *document) {
    if (!element) return NSZeroRect;
    NSArray *keys = @[
        (__bridge NSString *)kAXPositionAttribute,
        (__bridge NSString *)kAXSizeAttribute,
        (__bridge NSString *)kAXMinimizedAttribute,
        (__bridge NSString *)kAXDocumentAttribute
    ];
    CFArrayRef result = NULL;
    AXError status = AXUIElementCopyMultipleAttributeValues(element, (__bridge CFArrayRef)keys, 0, &result);
    NSArray *values = CFBridgingRelease(result);
    if (status != kAXErrorSuccess || values.count != keys.count) return NSZeroRect;
    id reduced = values[2];
    if (CFGetTypeID((__bridge CFTypeRef)reduced) == CFBooleanGetTypeID() && [reduced boolValue]) {
        if (miniaturized) *miniaturized = YES;
        return NSZeroRect;
    }
    if (document && ([values[3] isKindOfClass:NSString.class] || [values[3] isKindOfClass:NSURL.class])) *document = values[3];
    id p = values[0];
    id s = values[1];
    CGPoint origin;
    CGSize size;
    if (CFGetTypeID((__bridge CFTypeRef)p) != AXValueGetTypeID() ||
        CFGetTypeID((__bridge CFTypeRef)s) != AXValueGetTypeID() || !AXValueGetValue((__bridge AXValueRef)p, kAXValueCGPointType, &origin) ||
        !AXValueGetValue((__bridge AXValueRef)s, kAXValueCGSizeType, &size)) return NSZeroRect;
    return NSMakeRect(origin.x, BSDesktopTop() - origin.y - size.height, size.width, size.height);
}
static BOOL BSMovable(AXUIElementRef element) {
    Boolean settable = false;
    return AXUIElementIsAttributeSettable(element, kAXPositionAttribute, &settable) == kAXErrorSuccess && settable;
}

static BOOL BSSetOrigin(AXUIElementRef element, NSRect frame, NSPoint origin) {
    CGPoint p = CGPointMake(origin.x, BSDesktopTop() - origin.y - frame.size.height);
    AXValueRef value = AXValueCreate(kAXValueCGPointType, &p);
    AXError error = AXUIElementSetAttributeValue(element, kAXPositionAttribute, value);
    CFRelease(value);
    return error == kAXErrorSuccess;
}

static BSTRect BSGeometry(NSRect frame) {
    return (BSTRect){frame.origin.x, frame.origin.y, frame.size.width, frame.size.height};
}

static NSPoint BSPoint(BSTPoint point) {
    return NSMakePoint(point.x, point.y);
}

static NSURL *BSFileURL(id value) {
    NSURL *url;
    if ([value isKindOfClass:NSURL.class]) url = value;
    else if ([value isKindOfClass:NSString.class]) {
        url = [value hasPrefix:@"/"] ? [NSURL fileURLWithPath:value] : [NSURL URLWithString:value];
    }
    return url.isFileURL ? url.URLByResolvingSymlinksInPath.URLByStandardizingPath : nil;
}

@interface BSReferenceAnchor : NSObject
@property(nonatomic) int edge;
@property(nonatomic) double fraction;
@end

@implementation BSReferenceAnchor
@end
@interface BSReferenceBinding : NSObject
@property(nonatomic, strong) id accessibilityWindow;
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) NSURL *file;
@property(nonatomic, strong) NSURL *canonicalFile;
@property(nonatomic) NSUInteger foot;
@property(nonatomic) int edge;
@property(nonatomic) double fraction;
@property(nonatomic, copy) NSDictionary<NSNumber *, BSReferenceAnchor *> *secondaryFeet;
@property(nonatomic) BOOL resizing;
@property(nonatomic) NSRect lastFrame;
@property(nonatomic) NSPoint expectedOrigin;
@property(nonatomic) BOOL hasExpectedOrigin;
@property(nonatomic) NSUInteger unreadableTicks;
@end

@implementation BSReferenceBinding
@end

@interface BSReferenceRequest : NSObject
@property(nonatomic, strong) NSURL *url;
@property(nonatomic) NSInteger foot;
@property(nonatomic) BOOL previewStarted;
@end

@implementation BSReferenceRequest
@end
@interface BSReferenceTether ()
@property(nonatomic, weak) NSWindow *petWindow;
@property(nonatomic, copy) NSArray<NSValue *> *(^footPoints)(void);
@property(nonatomic, copy) void (^gripChanged)(NSUInteger, CGFloat, BOOL, NSPoint);
@property(nonatomic, copy) void (^fileDetached)(NSURL *, BOOL);
@property(nonatomic, strong) NSMutableArray<BSReferenceBinding *> *bindings;
@property(nonatomic, strong) NSMutableDictionary<NSURL *, BSReferenceRequest *> *opening;
@property(nonatomic, strong) BSReferenceBinding *candidate;
@property(nonatomic) CFTimeInterval contactSince;
@property(nonatomic) NSUInteger contactFoot;
@property(nonatomic) NSRect candidateFrame;
@property(nonatomic) BOOL candidateMoved;
@property(nonatomic) BOOL wasDown;
@property(nonatomic) BOOL hasPreviousMouse;
@property(nonatomic) NSPoint previousMouse;
@property(nonatomic) CGFloat dragSpeed;
@property(nonatomic) CFTimeInterval lastTick;
@property(nonatomic, weak) BSReferenceBinding *windowDriver;
@end

@implementation BSReferenceTether

- (instancetype)initWithPetWindow:(NSWindow *)window
                       footPoints:(NSArray<NSValue *> *(^)(void))footPoints
                       gripChanged:(void (^)(NSUInteger, CGFloat, BOOL, NSPoint))gripChanged
                       fileDetached:(void (^)(NSURL *, BOOL))fileDetached {
    self = [super init];
    if (self) {
        _petWindow = window;
        _footPoints = [footPoints copy];
        _gripChanged = [gripChanged copy];
        _fileDetached = [fileDetached copy];
        _bindings = [NSMutableArray array];
        _opening = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSUInteger)count { return self.bindings.count; }

- (void)requestWindowAccess {
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
}

- (AXUIElementRef)elementFor:(BSReferenceBinding *)binding {
    return (__bridge AXUIElementRef)binding.accessibilityWindow;
}

- (NSRect)frameFor:(BSReferenceBinding *)binding {
    if (binding.panel) return binding.panel.isVisible && !binding.panel.isMiniaturized ? binding.panel.frame : NSZeroRect;
    AXUIElementRef element = [self elementFor:binding];
    return BSWindowSnapshot(element, NULL, NULL);
}

- (BOOL)isAttached:(id)element {
    for (BSReferenceBinding *binding in self.bindings) {
        if ([binding.accessibilityWindow isEqual:element]) return YES;
    }
    return NO;
}

- (BOOL)isFootFree:(NSUInteger)foot {
    for (BSReferenceBinding *binding in self.bindings) if (binding.foot == foot || binding.secondaryFeet[@(foot)]) return NO;
    for (BSReferenceRequest *request in self.opening.allValues) if ((NSUInteger)request.foot == foot) return NO;
    return YES;
}

- (void)clearCandidate {
    if (self.contactSince) self.gripChanged(self.contactFoot, 0, NO, NSZeroPoint);
    self.candidate = nil;
    self.contactSince = 0;
    self.candidateMoved = NO;
}

- (void)attach:(BSReferenceBinding *)binding frame:(NSRect)frame foot:(NSUInteger)foot contact:(BSTContact)contact {
    binding.foot = foot;
    binding.edge = contact.edge;
    binding.fraction = contact.fraction;
    binding.lastFrame = frame;
    [self.bindings addObject:binding];
    NSArray<NSValue *> *feet = self.footPoints();
    NSMutableDictionary<NSNumber *, BSReferenceAnchor *> *secondary = [NSMutableDictionary dictionary];
    binding.secondaryFeet = secondary;
    NSUInteger additional = (contact.edge < 2 ? NSHeight(frame) : NSWidth(frame)) >= 360 ? 2 : 1;
    while (secondary.count < additional) {
        NSUInteger best = NSNotFound;
        CGFloat score = INFINITY;
        for (NSUInteger i = 0; i < feet.count; i++) {
            NSPoint p = feet[i].pointValue;
            if (!isfinite(p.x) || !isfinite(p.y) || ![self isFootFree:i]) continue;
            BSTContact hit = BSTNearest(BSGeometry(frame), (BSTPoint){p.x, p.y});
            CGFloat cost = hit.distance + 0.15 * hypot(p.x - contact.point.x, p.y - contact.point.y);
            if (cost < score) {
                score = cost;
                best = i;
            }
        }
        if (best == NSNotFound) break;
        NSPoint p = feet[best].pointValue;
        BSTContact hit = BSTNearest(BSGeometry(frame), (BSTPoint){p.x, p.y});
        BSReferenceAnchor *anchor = [BSReferenceAnchor new];
        anchor.edge = hit.edge;
        anchor.fraction = hit.fraction;
        secondary[@(best)] = anchor;
        binding.secondaryFeet = secondary;
        self.gripChanged(best, 1, YES, BSPoint(hit.point));
    }
    self.gripChanged(foot, 1, YES, BSPoint(contact.point));
    if (binding.file && self.fileAttached) self.fileAttached(binding.file);
}

- (void)remove:(BSReferenceBinding *)binding restore:(BOOL)restore {
    [self.bindings removeObjectIdenticalTo:binding];
    [binding.panel close];
    self.gripChanged(binding.foot, 0, NO, NSZeroPoint);
    for (NSNumber *foot in binding.secondaryFeet) self.gripChanged(foot.unsignedIntegerValue, 0, NO, NSZeroPoint);
    if (binding.file) self.fileDetached(binding.file, restore);
}

- (void)raiseReferences {
    BOOL trusted = AXIsProcessTrusted();
    for (BSReferenceBinding *binding in self.bindings) {
        if (binding.panel) [binding.panel orderFrontRegardless];
        else if (trusted) AXUIElementPerformAction([self elementFor:binding], kAXRaiseAction);
    }
}

- (void)detachAll {
    [self clearCandidate];
    for (BSReferenceRequest *request in self.opening.allValues) self.fileDetached(request.url, YES);
    [self.opening removeAllObjects];
    for (BSReferenceBinding *binding in self.bindings.copy) [self remove:binding restore:YES];
}

- (BSReferenceBinding *)windowAt:(NSPoint)mouse {
    CGPoint point = CGPointMake(mouse.x, BSDesktopTop() - mouse.y);
    NSArray *listed = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *row in listed) {
        if ([row[(__bridge NSString *)kCGWindowLayer] intValue] != 0) continue;
        CGRect bounds;
        NSDictionary *description = row[(__bridge NSString *)kCGWindowBounds];
        if (!description || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)description, &bounds) ||
            !CGRectContainsPoint(bounds, point)) continue;
        pid_t pid = [row[(__bridge NSString *)kCGWindowOwnerPID] intValue];
        BSReferenceBinding *match = nil;
        for (id window in BSWindows(pid)) {
            AXUIElementRef element = (__bridge AXUIElementRef)window;
            NSRect frame = BSWindowSnapshot(element, NULL, NULL);
            if (fabs(frame.origin.x - bounds.origin.x) > 6 ||
                fabs(BSDesktopTop() - NSMaxY(frame) - bounds.origin.y) > 6 ||
                fabs(NSWidth(frame) - bounds.size.width) > 8 || fabs(NSHeight(frame) - bounds.size.height) > 8) continue;
            if ([self isAttached:window] || !BSMovable(element) ||
                ![BSAttribute(element, kAXRoleAttribute) isEqual:(__bridge NSString *)kAXWindowRole] ||
                ![BSAttribute(element, kAXSubroleAttribute) isEqual:(__bridge NSString *)kAXStandardWindowSubrole]) return nil;
            if (match) return nil;
            AXUIElementSetMessagingTimeout(element, 0.12);
            BSReferenceBinding *binding = [BSReferenceBinding new];
            binding.accessibilityWindow = window;
            match = binding;
        }
        return match;
    }
    return nil;
}

- (void)trackCandidate:(NSArray<NSValue *> *)feet now:(CFTimeInterval)now mouseDown:(BOOL)down {
    if (!self.candidate) return;
    NSRect frame = [self frameFor:self.candidate];
    if (NSIsEmptyRect(frame) || (!down && !self.contactSince)) {
        [self clearCandidate];
        return;
    }
    CGFloat moved = hypot(frame.origin.x - self.candidateFrame.origin.x, NSMaxY(frame) - NSMaxY(self.candidateFrame));
    self.candidateMoved |= down && moved >= 3;
    if (!self.candidateMoved) return;
    NSUInteger foot = NSNotFound;
    BSTContact contact = {.distance = BSCatchDistance};
    for (NSUInteger i = 0; i < feet.count; i++) {
        if (![self isFootFree:i]) continue;
        NSPoint p = feet[i].pointValue;
        if (!isfinite(p.x) || !isfinite(p.y)) continue;
        BSTContact hit = BSTNearest(BSGeometry(frame), (BSTPoint){p.x, p.y});
        if (hit.distance < contact.distance) {
            foot = i;
            contact = hit;
        }
    }
    if (foot == NSNotFound) {
        if (self.contactSince) [self clearCandidate];
        return;
    }
    if (!self.contactSince || foot != self.contactFoot) {
        if (self.contactSince) self.gripChanged(self.contactFoot, 0, NO, NSZeroPoint);
        self.contactSince = now;
        self.contactFoot = foot;
    }
    CGFloat progress = (now - self.contactSince) / 1.5;
    if (progress >= 1) {
        BSReferenceBinding *binding = self.candidate;
        self.contactSince = 0;
        [self clearCandidate];
        [self attach:binding frame:frame foot:foot contact:contact];
    } else {
        self.gripChanged(foot, MAX(0.02, progress), NO, BSPoint(contact.point));
    }
}

- (BOOL)hasWindowAccess { return AXIsProcessTrusted(); }
- (BOOL)mouseDown { return (NSEvent.pressedMouseButtons & 1) != 0; }
- (NSPoint)mouseLocation { return NSEvent.mouseLocation; }

- (void)tickWithPetDragging:(BOOL)dragging {
    CFTimeInterval now = CACurrentMediaTime();
    if (self.lastTick && now - self.lastTick < 1.0 / 40.0) return;
    CGFloat dt = self.lastTick ? MIN(now - self.lastTick, 0.1) : 1.0 / 40.0;
    self.lastTick = now;
    BOOL down = [self mouseDown];
    BOOL startedPress = down && !self.wasDown;
    self.wasDown = down;
    BOOL mayCatch = startedPress && !dragging && self.count + self.opening.count < BSLimit;
    if (!self.count && !self.candidate && !mayCatch) {
        self.hasPreviousMouse = NO;
        return;
    }
    BOOL usesExternalWindow = self.candidate != nil;
    for (BSReferenceBinding *binding in self.bindings) {
        if (binding.accessibilityWindow) {
            usesExternalWindow = YES;
            break;
        }
    }
    NSPoint mouse = [self mouseLocation];
    self.dragSpeed = self.hasPreviousMouse ? hypot(mouse.x - self.previousMouse.x, mouse.y - self.previousMouse.y) / dt : 0;
    self.previousMouse = mouse;
    self.hasPreviousMouse = YES;
    mayCatch = mayCatch && !NSPointInRect(mouse, self.petWindow.frame);
    BOOL trusted = (mayCatch || usesExternalWindow) && [self hasWindowAccess];
    if (!down || dragging) self.windowDriver = nil;
    if (!trusted || dragging || self.count + self.opening.count >= BSLimit) {
        [self clearCandidate];
    } else if (startedPress) {
        [self clearCandidate];
        if (mayCatch) {
            self.candidate = [self windowAt:mouse];
            self.candidateFrame = [self frameFor:self.candidate];
        }
    }
    if (!self.count && !self.candidate) return;
    NSArray<NSValue *> *feet = self.footPoints();
    [self trackCandidate:feet now:now mouseDown:down];

    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    NSArray<BSReferenceBinding *> *bindings = self.bindings.copy;
    for (BSReferenceBinding *binding in bindings) {
        BOOL miniaturized = NO;
        id document = nil;
        NSRect frame = binding.panel ? [self frameFor:binding] :
            trusted ? BSWindowSnapshot([self elementFor:binding], &miniaturized, &document) : NSZeroRect;
        if (binding.file && !binding.panel && !NSIsEmptyRect(frame)) {
            NSURL *current = BSFileURL(document);
            if (current && ![current isEqual:binding.canonicalFile]) {
                [frames addObject:[NSValue valueWithRect:NSZeroRect]];
                [self remove:binding restore:YES];
                continue;
            }
        }
        [frames addObject:[NSValue valueWithRect:frame]];
        NSPoint footPoint = binding.foot < feet.count ? feet[binding.foot].pointValue : NSMakePoint(NAN, NAN);
        BOOL validFoot = isfinite(footPoint.x) && isfinite(footPoint.y);
        if (NSIsEmptyRect(frame) || !validFoot) {
            // AX calls can occasionally time out while an external app is busy.
            if ((!trusted && !binding.panel) || binding.panel || !validFoot ||
                miniaturized ||
                ++binding.unreadableTicks >= 4) [self remove:binding restore:YES];
            continue;
        }
        binding.unreadableTicks = 0;
        BOOL resized = !NSEqualSizes(frame.size, binding.lastFrame.size);
        binding.resizing = down && (resized || binding.resizing);
        if (binding.resizing && self.windowDriver == binding) self.windowDriver = nil;
        NSPoint expected = binding.hasExpectedOrigin ? binding.expectedOrigin : binding.lastFrame.origin;
        CGFloat unexpected = hypot(frame.origin.x - expected.x, frame.origin.y - expected.y);
        binding.hasExpectedOrigin = NO;
        if (down && !dragging && !binding.resizing && unexpected > 2.5 &&
            (self.windowDriver == binding || (!self.windowDriver && NSPointInRect(mouse, NSInsetRect(frame, -40, -40))))) {
            self.windowDriver = binding;
            NSPoint foot = feet[binding.foot].pointValue;
            NSPoint anchor = BSPoint(BSTAnchor(BSGeometry(frame), binding.edge, binding.fraction));
            CGFloat dx = anchor.x - foot.x;
            CGFloat dy = anchor.y - foot.y;
            if (BSTBreakaway(hypot(dx, dy), self.dragSpeed, YES)) {
                [self remove:binding restore:NO];
                self.windowDriver = nil;
                continue;
            }
            NSPoint origin = self.petWindow.frame.origin;
            [self.petWindow setFrameOrigin:NSMakePoint(origin.x + dx * 0.82, origin.y + dy * 0.82)];
            feet = self.footPoints();
        }
        binding.lastFrame = frame;
    }

    for (NSUInteger i = 0; i < bindings.count; i++) {
        BSReferenceBinding *binding = bindings[i];
        NSRect frame = frames[i].rectValue;
        if (NSIsEmptyRect(frame) || ![self.bindings containsObject:binding]) continue;
        NSPoint anchor = BSPoint(BSTAnchor(BSGeometry(frame), binding.edge, binding.fraction));
        NSPoint foot = feet[binding.foot].pointValue;
        CGFloat dx = foot.x - anchor.x, dy = foot.y - anchor.y;
        CGFloat distance = hypot(dx, dy);
        if (BSTBreakaway(distance, self.dragSpeed, dragging)) {
            [self remove:binding restore:NO];
            continue;
        }
        if (self.windowDriver != binding && !binding.resizing && distance > 1.3) {
            CGFloat blend = 1 - exp(-dt * 17);
            NSPoint origin = NSMakePoint(frame.origin.x + dx * blend, frame.origin.y + dy * blend);
            if (binding.panel) {
                [binding.panel setFrameOrigin:origin];
                binding.expectedOrigin = binding.panel.frame.origin;
                binding.hasExpectedOrigin = YES;
                frame = binding.panel.frame;
            } else if (BSSetOrigin([self elementFor:binding], frame, origin)) {
                binding.expectedOrigin = origin;
                binding.hasExpectedOrigin = YES;
                frame.origin = origin;
            }
            anchor = BSPoint(BSTAnchor(BSGeometry(frame), binding.edge, binding.fraction));
        }
        self.gripChanged(binding.foot, 1, YES, anchor);
        for (NSNumber *index in binding.secondaryFeet) {
            BSReferenceAnchor *grip = binding.secondaryFeet[index];
            NSPoint point = BSPoint(BSTAnchor(BSGeometry(frame), grip.edge, grip.fraction));
            self.gripChanged(index.unsignedIntegerValue, 1, YES, point);
        }
    }
}

- (NSUInteger)freeFoot:(NSInteger)preferred points:(NSArray<NSValue *> *)feet {
    size_t occupied[feet.count ?: 1];
    size_t n = 0;
    for (NSUInteger foot = 0; foot < feet.count; foot++) {
        NSPoint p = feet[foot].pointValue;
        if (!isfinite(p.x) || !isfinite(p.y) || ![self isFootFree:foot]) occupied[n++] = foot;
        else if (preferred >= 0 && foot == (NSUInteger)preferred) return foot;
    }
    return BSTFreeFoot(feet.count, occupied, n);
}

- (NSView *)previewWithObject:(id)object {
    NSRect frame = NSMakeRect(0, 0, 440, 300);
    if ([object isKindOfClass:AVURLAsset.class]) {
        AVPlayerView *view = [[AVPlayerView alloc] initWithFrame:frame];
        view.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:object]];
        return view;
    }
    if (!object) return nil;
    if (CFGetTypeID((__bridge CFTypeRef)object) == CGImageGetTypeID()) {
        NSImageView *view = [[NSImageView alloc] initWithFrame:frame];
        view.image = [[NSImage alloc] initWithCGImage:(__bridge CGImageRef)object size:NSZeroSize];
        view.imageScaling = NSImageScaleProportionallyUpOrDown;
        return view;
    }
    if (![object isKindOfClass:NSString.class]) return nil;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    NSTextView *text = [[NSTextView alloc] initWithFrame:scroll.bounds];
    text.editable = NO;
    text.verticallyResizable = YES;
    text.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    text.string = object;
    text.autoresizingMask = NSViewWidthSizable;
    text.textContainer.widthTracksTextView = YES;
    scroll.documentView = text;
    scroll.hasVerticalScroller = YES;
    return scroll;
}

- (void)makePreviewForFile:(NSURL *)url request:(BSReferenceRequest *)request {
    if (self.opening[url] != request || request.previewStarted) return;
    request.previewStarted = YES;
    void (^prepared)(id) = ^(id object) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.opening[url] != request) return;
            [self finishFile:url binding:nil content:[self previewWithObject:object]];
        });
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.opening[url] == request) prepared(nil);
    });
    static dispatch_queue_t preparationQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        preparationQueue = dispatch_queue_create("com.luminousquill.bluestarpet.preview",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    dispatch_async(preparationQueue, ^{
        @autoreleasepool {
            NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
            NSString *type = [workspace typeOfFile:url.path error:NULL];
            NSNumber *size;
            [url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
            if (type && [workspace type:type conformsToType:@"public.image"]) {
                CGImageRef image = NULL;
                if (size && size.unsignedLongLongValue <= 64 * 1024 * 1024) {
                    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
                    if (source) {
                        NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
                        double w = [properties[(__bridge NSString *)kCGImagePropertyPixelWidth] doubleValue];
                        double h = [properties[(__bridge NSString *)kCGImagePropertyPixelHeight] doubleValue];
                        NSDictionary *options = @{
                            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@1536
                        };
                        if (w > 0 && h > 0 && w * h <= 60 * 1000 * 1000)
                            image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
                        CFRelease(source);
                    }
                }
                prepared(CFBridgingRelease(image));
                return;
            }
            if (type && ([workspace type:type conformsToType:@"public.movie"] ||
                         [workspace type:type conformsToType:@"public.audio"])) {
                AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
                [asset loadValuesAsynchronouslyForKeys:@[@"playable"] completionHandler:^{
                    BOOL playable = [asset statusOfValueForKey:@"playable" error:NULL] == AVKeyValueStatusLoaded && asset.playable;
                    prepared(playable ? asset : nil);
                }];
                return;
            }
            NSString *text = size && size.unsignedLongLongValue <= 512 * 1024
                ? [NSString stringWithContentsOfURL:url usedEncoding:NULL error:NULL] : nil;
            prepared(text);
        }
    });
}
- (BOOL)finishFile:(NSURL *)url binding:(BSReferenceBinding *)binding content:(NSView *)content {
    BSReferenceRequest *request = self.opening[url];
    [self.opening removeObjectForKey:url];
    NSArray<NSValue *> *feet = self.footPoints();
    NSUInteger foot = [self freeFoot:request.foot points:feet];
    if (self.count >= BSLimit || foot >= feet.count) {
        self.fileDetached(request.url, YES);
        return NO;
    }
    NSPoint position = feet[foot].pointValue;
    [self clearCandidate];
    if (!binding) {
        if (!content) {
            self.fileDetached(request.url, YES);
            if (self.previewFailed) self.previewFailed(request.url, @"无法预览此文件，已送回星轨");
            return NO;
        }
        binding = [BSReferenceBinding new];
        NSScreen *screen = self.petWindow.screen ?: NSScreen.screens.firstObject;
        CGFloat x = position.x < NSMidX(screen.visibleFrame) ? position.x + 3 : position.x - 443;
        CGFloat y = BSTClamp(position.y - 150, NSMinY(screen.visibleFrame), NSMaxY(screen.visibleFrame) - 330);
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(x, y, 440, 300)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                                                             NSWindowStyleMaskNonactivatingPanel
                                                     backing:NSBackingStoreBuffered defer:NO];
        panel.title = url.lastPathComponent;
        panel.contentView = content;
        panel.level = NSFloatingWindowLevel;
        panel.hidesOnDeactivate = NO;
        panel.releasedWhenClosed = NO;
        panel.minSize = NSMakeSize(220, 120);
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        binding.panel = panel;
        [panel orderFrontRegardless];
    }
    NSRect frame = [self frameFor:binding];
    if (NSIsEmptyRect(frame)) {
        [binding.panel close];
        self.fileDetached(request.url, YES);
        return NO;
    }
    binding.file = request.url;
    binding.canonicalFile = url;
    BSTContact contact = BSTNearest(BSGeometry(frame), (BSTPoint){position.x, position.y});
    [self attach:binding frame:frame foot:foot contact:contact];
    return YES;
}

- (void)findFile:(NSURL *)url pid:(pid_t)pid request:(BSReferenceRequest *)request attempts:(NSUInteger)attempts {
    if (self.opening[url] != request) return;
    if (AXIsProcessTrusted() && pid > 0) {
        BSReferenceBinding *match = nil;
        for (id window in BSWindows(pid)) {
            AXUIElementRef element = (__bridge AXUIElementRef)window;
            if (![BSFileURL(BSAttribute(element, kAXDocumentAttribute)) isEqual:url] ||
                [BSAttribute(element, kAXMinimizedAttribute) boolValue] || !BSMovable(element) ||
                NSIsEmptyRect(BSWindowSnapshot(element, NULL, NULL))) continue;
            if (match || [self isAttached:window]) {
                match = nil;
                break;
            }
            match = [BSReferenceBinding new];
            match.accessibilityWindow = window;
        }
        if (match) {
            [self finishFile:url binding:match content:nil];
            return;
        }
        if (attempts) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self findFile:url pid:pid request:request attempts:attempts - 1];
            });
            return;
        }
    }
    [self makePreviewForFile:url request:request];
}

- (BOOL)canPinURL:(NSURL *)url nearFoot:(NSInteger)foot {
    url = BSFileURL(url);
    if (!url || self.count + self.opening.count >= BSLimit || self.opening[url]) return NO;
    for (BSReferenceBinding *binding in self.bindings) if ([url isEqual:binding.canonicalFile]) return NO;
    NSArray<NSValue *> *feet = self.footPoints();
    NSUInteger available = [self freeFoot:foot points:feet];
    if (available >= feet.count || (foot >= 0 && available != (NSUInteger)foot)) return NO;
    NSNumber *isRegular;
    if (![url getResourceValue:&isRegular forKey:NSURLIsRegularFileKey error:NULL] || !isRegular.boolValue) return NO;
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSString *type = [workspace typeOfFile:url.path error:NULL];
    NSArray<NSString *> *types = @[@"public.text", @"public.image", @"public.movie", @"public.audio", @"public.json"];
    BOOL supported = NO;
    for (NSString *base in types) if (type && [workspace type:type conformsToType:base]) supported = YES;
    if (!supported && ![@[@"json", @"txt", @"md", @"log", @"csv", @"xml", @"yaml", @"yml"] containsObject:url.pathExtension.lowercaseString]) return NO;
    return YES;
}

- (BSReferenceRequest *)requestForOriginalURL:(NSURL *)original canonicalURL:(NSURL *)url nearFoot:(NSInteger)foot {
    BSReferenceRequest *request = [BSReferenceRequest new];
    request.url = original;
    request.foot = (NSInteger)[self freeFoot:foot points:self.footPoints()];
    self.opening[url] = request;
    return request;
}

- (BOOL)openAndPinURL:(NSURL *)original nearFoot:(NSInteger)foot {
    if (![self canPinURL:original nearFoot:foot]) return NO;
    NSURL *url = BSFileURL(original);
    BSReferenceRequest *request = [self requestForOriginalURL:original canonicalURL:url nearFoot:foot];
    if (![self hasWindowAccess]) {
        [self makePreviewForFile:url request:request];
        return YES;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self makePreviewForFile:url request:request];
    });
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    [NSWorkspace.sharedWorkspace openURL:url configuration:configuration completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self findFile:url pid:error ? 0 : app.processIdentifier request:request attempts:12];
        });
    }];
    return YES;
}

- (BOOL)openPreviewAndPinURL:(NSURL *)original nearFoot:(NSInteger)foot {
    if (![self canPinURL:original nearFoot:foot]) return NO;
    NSURL *url = BSFileURL(original);
    BSReferenceRequest *request = [self requestForOriginalURL:original canonicalURL:url nearFoot:foot];
    [self makePreviewForFile:url request:request];
    return YES;
}

@end
