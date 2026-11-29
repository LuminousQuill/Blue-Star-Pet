#import "ResonanceEffects.h"
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>

typedef NS_ENUM(NSInteger, BSEffectKind) {
    BSEffectWave,
    BSEffectWindup,
    BSEffectMeal
};

static NSRect Around(NSPoint center, CGFloat radius)
{
    return NSMakeRect(center.x-radius, center.y-radius, 2*radius, 2*radius);
}

static CGFloat RadiusAt(CGFloat radius, CGFloat progress)
{
    CGFloat t = MIN(1, MAX(0, progress));
    return 12 + radius * (1 - pow(1 - t, 1.45));
}

static NSRect QuartzRect(NSRect cocoa, CGFloat primaryTop)
{
    return NSMakeRect(cocoa.origin.x, primaryTop - NSMaxY(cocoa), cocoa.size.width, cocoa.size.height);
}

static BOOL AlreadyAllowedToCapture(void)
{
    // The Catalina SDK does not declare this entry point. Treat an unavailable
    // symbol exactly like missing authorization and keep the drawn caustics.
    static bool (*preflight)(void);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        preflight = (bool (*)(void))dlsym(RTLD_DEFAULT, "CGPreflightScreenCaptureAccess");
    });
    return preflight && preflight();
}

static NSArray<NSValue *> *ReflectedCenters(NSPoint origin, NSRect screen, CGFloat reach)
{
    if (!NSPointInRect(origin, screen)) return @[];
    NSPoint candidates[] = {
        {2*NSMinX(screen) - origin.x, origin.y}, {2*NSMaxX(screen) - origin.x, origin.y},
        {origin.x, 2*NSMinY(screen) - origin.y}, {origin.x, 2*NSMaxY(screen) - origin.y}
    };
    NSMutableArray *visible = NSMutableArray.array;
    for (NSUInteger i = 0; i < 4; i++) {
        if (NSIntersectsRect(Around(candidates[i], reach), screen)) {
            [visible addObject:[NSValue valueWithPoint:candidates[i]]];
        }
    }
    return visible;
}

@interface BSEffectView : NSView
@property(nonatomic) BSEffectKind kind;
@property(nonatomic) NSPoint center;
@property(nonatomic) CGFloat lifetime;
@property(nonatomic) CGFloat born;
@property(nonatomic) CGFloat strength;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat progress;
@property(nonatomic, copy) NSArray<NSValue *> *reflections;
@property(nonatomic, strong) NSImage *capture;
@property(nonatomic) NSRect captureRect;
- (void)advanceTo:(CGFloat)progress;
@end

@implementation BSEffectView

- (void)invalidateFrontAt:(NSPoint)center previous:(CGFloat)previous radius:(CGFloat)radius
{
    // A moving front only changes thin arcs. Invalidate their swept bounds
    // rather than repainting the full display-sized overlay on every tick.
    for (NSUInteger i = 0; i < 16; i++) {
        CGFloat a = i*M_PI/8, b = (i+1)*M_PI/8;
        CGFloat xs[] = {cos(a)*previous, cos(b)*previous, cos(a)*radius, cos(b)*radius};
        CGFloat ys[] = {sin(a)*previous, sin(b)*previous, sin(a)*radius, sin(b)*radius};
        CGFloat left = MIN(MIN(xs[0], xs[1]), MIN(xs[2], xs[3]));
        CGFloat right = MAX(MAX(xs[0], xs[1]), MAX(xs[2], xs[3]));
        CGFloat bottom = MIN(MIN(ys[0], ys[1]), MIN(ys[2], ys[3]));
        CGFloat top = MAX(MAX(ys[0], ys[1]), MAX(ys[2], ys[3]));
        NSRect band = NSMakeRect(center.x+left, center.y+bottom, right-left, top-bottom);
        [self setNeedsDisplayInRect:NSIntersectionRect(self.bounds, NSInsetRect(band, -15, -15))];
    }
}

- (void)advanceTo:(CGFloat)progress
{
    CGFloat previous = self.progress;
    self.progress = progress;
    if (self.kind != BSEffectWave) {
        self.needsDisplay = YES;
        return;
    }
    CGFloat old = RadiusAt(self.radius, previous), current = RadiusAt(self.radius, progress);
    [self invalidateFrontAt:self.center previous:old radius:current];
    for (NSValue *mirror in self.reflections) {
        [self invalidateFrontAt:mirror.pointValue previous:old radius:current];
    }
}

- (void)strokeAt:(NSPoint)p radius:(CGFloat)radius width:(CGFloat)width color:(NSColor *)color
{
    NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect:Around(p, radius)];
    path.lineWidth = width;
    [color setStroke];
    [path stroke];
}

- (void)refractAtRadius:(CGFloat)radius width:(CGFloat)width amount:(CGFloat)amount opacity:(CGFloat)opacity
{
    if (!self.capture || opacity <= .01) return;
    NSRect aperture = Around(self.center, radius + width);
    if (!NSIntersectsRect(aperture, self.captureRect)) return;
    NSBezierPath *edge = [NSBezierPath bezierPathWithOvalInRect:aperture];
    if (radius > width) {
        [edge appendBezierPathWithOvalInRect:Around(self.center, radius-width)];
        edge.windingRule = NSEvenOddWindingRule;
    }
    [NSGraphicsContext saveGraphicsState];
    [edge addClip];
    NSRect captured = self.captureRect;
    [[NSBezierPath bezierPathWithRect:NSInsetRect(captured, 3, 3)] addClip];
    NSRect warped = NSMakeRect(self.center.x + (captured.origin.x-self.center.x)*amount,
                               self.center.y + (captured.origin.y-self.center.y)*amount,
                               captured.size.width*amount, captured.size.height*amount);
    [self.capture drawInRect:warped fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                    fraction:opacity respectFlipped:YES hints:nil];
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawWaveAt:(NSPoint)p radius:(CGFloat)radius time:(CGFloat)t reflected:(BOOL)reflected
{
    CGFloat alpha = pow(1-t, .72) * (.22 + self.strength*.46) * (reflected ? .37 : 1);
    CGFloat spread = 2.0 + self.strength * 5.0 * (1 - t);
    if (!reflected) [self refractAtRadius:radius width:spread*1.8 amount:1.025 opacity:alpha*.65];
    [self strokeAt:p radius:radius width:spread*2.4
             color:[NSColor colorWithSRGBRed:.2 green:.55 blue:1 alpha:alpha*.16]];
    [self strokeAt:p radius:radius width:spread
             color:[NSColor colorWithSRGBRed:.42 green:.78 blue:1 alpha:alpha*.45]];
    [self strokeAt:p radius:radius width:.8 + self.strength
             color:[NSColor colorWithSRGBRed:.8 green:.96 blue:1 alpha:alpha]];
}

- (void)drawLens:(CGFloat)t
{
    BOOL windup = self.kind == BSEffectWindup;
    CGFloat fade = windup ? sin(t*M_PI_2) * pow(1-t, .28) : pow(1-t, 1.35);
    CGFloat r = windup ? 25 + (1-t)*73 : 22 + self.radius*sin(t*M_PI_2);
    [self refractAtRadius:r width:windup ? 12 : 9 amount:windup ? .962 : 1.035 opacity:fade*.72];

    NSColor *core = windup ?
        [NSColor colorWithSRGBRed:.36 green:.53 blue:1 alpha:.38*fade] :
        [NSColor colorWithSRGBRed:.39 green:.92 blue:1 alpha:(.31 + self.strength*.18)*fade];
    NSGradient *haze = [[NSGradient alloc] initWithStartingColor:core endingColor:[core colorWithAlphaComponent:0]];
    [haze drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:Around(self.center, r*1.24)]
              relativeCenterPosition:NSZeroPoint];
    [self strokeAt:self.center radius:r width:9 color:[core colorWithAlphaComponent:.14*fade]];

    for (NSInteger i = 0; i < (windup ? 5 : 2 + (NSInteger)(self.strength*4)); i++) {
        CGFloat a = i*2.39996 + t*(windup ? 4 : 1);
        NSBezierPath *caustic = NSBezierPath.bezierPath;
        [caustic appendBezierPathWithArcWithCenter:self.center radius:r+i*3
            startAngle:a*180/M_PI endAngle:a*180/M_PI + (windup ? 24+24*t : 38-18*t)];
        caustic.lineWidth = 1.5 + .5*i;
        [[NSColor colorWithSRGBRed:.72 green:.93 blue:1 alpha:fade*(.53-.05*i)] setStroke];
        [caustic stroke];
    }
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSRectFillUsingOperation(dirtyRect, NSCompositingOperationClear);
    CGFloat t = self.progress;
    if (t >= 1) return;
    if (self.kind != BSEffectWave) {
        [self drawLens:t];
        return;
    }
    CGFloat r = RadiusAt(self.radius, t);
    [self drawWaveAt:self.center radius:r time:t reflected:NO];
    for (NSValue *mirror in self.reflections) {
        [self drawWaveAt:mirror.pointValue radius:r time:t reflected:YES];
    }
}
@end

@interface BSResonanceEffects ()
@property(nonatomic, strong) NSMutableArray<NSPanel *> *panels;
@property(nonatomic, strong) NSTimer *timer;
@end

@implementation BSResonanceEffects

- (instancetype)init
{
    self = [super init];
    if (self) _panels = NSMutableArray.array;
    return self;
}

- (void)dealloc { [self close]; }

- (void)tick
{
    [self tickAt:CACurrentMediaTime()];
}

- (void)tickAt:(NSTimeInterval)time
{
    for (NSPanel *panel in self.panels.copy) {
        BSEffectView *view = (BSEffectView *)panel.contentView;
        CGFloat t = (time-view.born)/view.lifetime;
        if (t >= 1) {
            [panel orderOut:nil];
            [self.panels removeObjectIdenticalTo:panel];
            continue;
        }
        [view advanceTo:MAX(0, t)];
    }
    if (!self.panels.count) [self close];
}

- (void)close
{
    [self.timer invalidate];
    self.timer = nil;
    for (NSPanel *panel in self.panels) [panel orderOut:nil];
    [self.panels removeAllObjects];
}

- (void)emitAt:(NSPoint)p strength:(CGFloat)strength range:(CGFloat)range
{
    if (range <= 0) return;
    strength = MAX(0, MIN(1, strength));
    BOOL grand = strength >= .75;
    [self addAt:p kind:BSEffectWave strength:strength
         radius:(grand ? 930 : 210 + 390*strength)*range lifetime:grand ? 3.1 : 1.4];
}

- (void)windupAt:(NSPoint)p
{
    [self addAt:p kind:BSEffectWindup strength:1 radius:108 lifetime:1.35];
}

- (void)mealAt:(NSPoint)p tier:(NSInteger)tier
{
    tier = MIN(4, MAX(1, tier));
    [self addAt:p kind:BSEffectMeal strength:tier*.25 radius:30+10*tier lifetime:.64+.19*tier];
}

- (void)addAt:(NSPoint)p kind:(BSEffectKind)kind strength:(CGFloat)strength radius:(CGFloat)radius lifetime:(CGFloat)lifetime
{
    NSArray<NSScreen *> *screens = NSScreen.screens;
    BOOL canCapture = self.desktopRefractionEnabled && AlreadyAllowedToCapture();
    CGFloat primaryTop = NSMaxY(screens.firstObject.frame);
    NSTimeInterval born = CACurrentMediaTime();
    NSMutableArray<NSPanel *> *newPanels = NSMutableArray.array;
    for (NSScreen *screen in screens) {
        NSRect frame = NSIntersectionRect(screen.frame, Around(p, radius + 35));
        if (NSIsEmptyRect(frame)) continue;
        BSEffectView *view = [[BSEffectView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
        view.center = NSMakePoint(p.x-frame.origin.x, p.y-frame.origin.y);
        view.kind = kind;
        view.strength = strength;
        view.born = born;
        view.radius = radius;
        view.lifetime = lifetime;
        if (kind == BSEffectWave && strength >= .75) {
            NSMutableArray *mirrors = NSMutableArray.array;
            for (NSValue *point in ReflectedCenters(p, screen.frame, radius+12)) {
                NSPoint m = point.pointValue;
                [mirrors addObject:[NSValue valueWithPoint:NSMakePoint(m.x-frame.origin.x,m.y-frame.origin.y)]];
            }
            view.reflections = mirrors;
        }
        if (canCapture) {
            NSRect local = NSIntersectionRect(frame, Around(p, 125));
            if (!NSIsEmptyRect(local)) {
                CGImageRef image = CGWindowListCreateImage(QuartzRect(local, primaryTop),
                    kCGWindowListOptionOnScreenOnly, kCGNullWindowID, kCGWindowImageBestResolution);
                if (image) {
                    view.capture = [[NSImage alloc] initWithCGImage:image size:local.size];
                    view.captureRect = NSOffsetRect(local, -frame.origin.x, -frame.origin.y);
                    CGImageRelease(image);
                }
            }
        }
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        panel.releasedWhenClosed = NO;
        panel.opaque = NO;
        panel.backgroundColor = NSColor.clearColor;
        panel.hasShadow = NO;
        panel.hidesOnDeactivate = NO;
        panel.level = NSFloatingWindowLevel - 1;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
            NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
        panel.ignoresMouseEvents = YES;
        panel.contentView = view;
        [newPanels addObject:panel];
    }
    for (NSPanel *panel in newPanels) {
        [panel orderFrontRegardless];
        BSEffectView *view = (BSEffectView *)panel.contentView;
        // AppKit may constrain or round the requested frame when ordering the
        // panel. Translate all three coordinate sets to the actual drawable.
        NSPoint actual = [view convertPoint:[panel convertPointFromScreen:p] fromView:nil];
        CGFloat dx = actual.x - view.center.x, dy = actual.y - view.center.y;
        view.center = actual;
        if (view.capture) view.captureRect = NSOffsetRect(view.captureRect, dx, dy);
        NSMutableArray *mirrors = NSMutableArray.array;
        for (NSValue *point in view.reflections) {
            NSPoint mirror = point.pointValue;
            [mirrors addObject:[NSValue valueWithPoint:NSMakePoint(mirror.x+dx, mirror.y+dy)]];
        }
        view.reflections = mirrors;
        view.needsDisplay = YES;
    }
    [self.panels addObjectsFromArray:newPanels];
    if (self.panels.count && !self.timer) {
        __weak BSResonanceEffects *weakSelf = self;
        self.timer = [NSTimer timerWithTimeInterval:1.0/48 repeats:YES block:^(NSTimer *timer) {
            (void)timer;
            [weakSelf tick];
        }];
        [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}
@end
