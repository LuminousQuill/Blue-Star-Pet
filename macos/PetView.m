#import "PetView.h"
#import "OrbitShelf.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

typedef struct {
    int sx, sy, sw, sh;
    CGFloat x, y, w, h, hipX, hipY, bearing, radius;
} BSLeg;

static const BSLeg Legs[] = {
#include "art/Legs.inc"
};

enum { BSLegCount = sizeof(Legs) / sizeof(Legs[0]) };

static CGFloat Clamp(CGFloat x) { return fmax(0, fmin(1, x)); }
static CGFloat Ease(CGFloat x) { x = Clamp(x); return x * x * (3 - 2 * x); }
static CGFloat Beat(CGFloat age, CGFloat rise, CGFloat hold, CGFloat end) {
    return Ease(age / rise) * (1 - Ease((age - hold) / (end - hold)));
}
static NSPoint Add(NSPoint a, NSPoint b) { return NSMakePoint(a.x + b.x, a.y + b.y); }
static NSPoint Scale(NSPoint p, CGFloat scale) { return NSMakePoint(p.x * scale, p.y * scale); }
static void Starburst(CGContextRef context, CGPoint center, CGFloat size, CGFloat angle, NSInteger rays) {
    CGContextBeginPath(context);
    for (NSInteger i = 0; i < 2 * rays; ++i) {
        CGFloat a = angle + M_PI * i / rays;
        CGFloat r = size * (i % 2 ? .23 : (i % 4 ? .70 : 1));
        CGPoint p = Add(center, NSMakePoint(cos(a) * r, sin(a) * r));
        if (i == 0) CGContextMoveToPoint(context, p.x, p.y);
        else CGContextAddLineToPoint(context, p.x, p.y);
    }
    CGContextClosePath(context);
    CGContextFillPath(context);
}

typedef NS_ENUM(NSInteger, BSIdleAct) {
    BSWind, BSMeteor, BSListen, BSChart, BSPoint, BSFigureEight, BSFan, BSBow, BSCurl, BSGlide,
    BSProbe, BSDip, BSStardust, BSBank, BSPointFan, BSSag, BSRim, BSSlip, BSUnfurl, BSIdleCount
};
static const CGFloat IdleDuration[] = {2.85, 3.2, 3.75, 3.3, 6.4, 5.2, 3.4, 4, 3.55, 4.2,
    2.70, 3.85, 3, 4.18, 8, 3.18, 2.62, 2.78, 3.60};
static const NSInteger IdleOrder[] = {BSWind, BSMeteor, BSListen, BSPoint, BSFigureEight, BSChart, BSFan, BSBow, BSCurl, BSGlide,
    BSProbe, BSDip, BSStardust, BSBank, BSPointFan, BSSag, BSRim, BSSlip, BSUnfurl};
static const struct {
    NSUInteger count;
    NSInteger closesTo;
    NSInteger from[7];
    NSPoint stars[8];
} Charts[] = {
    {4, -1, {0,1,2}, {{-30,16},{-12,-8},{9,4},{23,-19}}},
    {7, 3, {0,1,2,3,4,5,6}, {{-33,-13},{-23,-9},{-15,1},{-4,5},{3,19},{24,13},{29,-4}}},
    {7, -1, {0,1,2,1,4,1}, {{-8,19},{1,1},{-16,-5},{-32,-16},{16,7},{31,1},{10,-19}}},
    {5, 0, {0,1,2,3,4}, {{-25,-17},{24,-17},{0,0},{-23,17},{24,17}}},
    {7, 0, {0,1,2,3,4,5,6}, {{-25,14},{-32,-13},{-13,0},{0,-19},{13,0},{32,-13},{25,14}}},
    {8, 0, {0,1,2,3,4,5,6}, {{-24,-13},{-30,1},{-20,14},{0,19},{18,10},{27,-12},{11,0},{-8,2}}},
};
enum { BSChartCount = sizeof(Charts) / sizeof(Charts[0]) };

enum { MeteorSamples = 48 };
typedef struct {
    CGPoint heading, side, path[MeteorSamples + 1];
    CGFloat turn, impact, speed, arcLength, angle, pull, start;
} BSMeteorTrack;

static CGPoint MeteorHeading(BSMeteorTrack *track, CGFloat progress) {
    CGFloat angle = track->angle * pow(progress, track->pull);
    return Add(Scale(track->heading, cos(angle)), Scale(track->side, -sin(angle)));
}

static BSMeteorTrack MeteorTrack(NSInteger pattern, CGPoint heading, CGFloat hand, BOOL second) {
    static const CGFloat lengths[] = {184, 230, 197, 204};
    static const CGFloat angles[] = {153, 155, 151, 142};
    static const CGFloat pulls[] = {3.55, 2.95, 3.23, 3.15};
    static const CGFloat speeds[] = {296, 310, 304, 323};
    BSMeteorTrack track = {0};
    track.heading = heading;
    track.side = NSMakePoint(-heading.y * hand, heading.x * hand);
    track.arcLength = lengths[pattern] + (second ? 30 : 0);
    track.angle = angles[pattern] * M_PI / 180;
    track.pull = pulls[pattern];
    track.speed = speeds[pattern];
    track.start = second ? .12 : 0;
    track.turn = track.start + 295 / track.speed;
    track.impact = track.turn + track.arcLength / (track.speed * (1 + .88 / 3));
    for (NSInteger i = 1; i <= MeteorSamples; ++i) {
        CGPoint midpoint = MeteorHeading(&track, (i - .5) / MeteorSamples);
        track.path[i] = Add(track.path[i - 1], Scale(midpoint, track.arcLength / MeteorSamples));
    }
    return track;
}

static CGPoint MeteorPosition(BSMeteorTrack *track, CGFloat age) {
    CGPoint end = track->path[MeteorSamples];
    if (age <= track->turn) return Add(Scale(track->heading, track->speed * (age - track->turn)), Scale(end, -1));
    CGFloat u = Clamp((age - track->turn) / (track->impact - track->turn));
    CGFloat index = MeteorSamples * (u + .88 * u * u * u / 3) / (1 + .88 / 3);
    NSInteger a = MIN(MeteorSamples - 1, (NSInteger)index);
    CGFloat blend = index - a;
    return Add(Add(Scale(track->path[a], 1 - blend), Scale(track->path[a + 1], blend)), Scale(end, -1));
}

@interface BSMeteorView : NSView
@property (nonatomic, copy) void (^paint)(CGContextRef);
@end

@implementation BSMeteorView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(context, dirtyRect);
    if (self.paint) self.paint(context);
}
@end

@implementation BSPetView {
    CGImageRef _sprites[BSLegCount];
    CGImageRef _galaxy;
    CGPathRef _heart;
    CGPathRef _star;
    CGGradientRef _aura;
    NSData *_atlasPixels;
    size_t _atlasStride;
    CFTimeInterval _start, _lastDraw, _coreAction, _legAction;
    CGFloat _release, _duration;
    NSInteger _activeLeg;
    NSPoint _drawVelocity;
    BOOL _dragInside;
    NSPoint _toes[BSLegCount], _gripTarget[BSLegCount], _gaze, _idleOffset, _idleDirection;
    CGFloat _grip[BSLegCount], _pressure, _idleWeight, _idleAge, _stageOpacity, _stageScale;
    CGFloat _stageBeginningOpacity;
    BOOL _gripTargetValid[BSLegCount], _stageAppearing, _blink;
    NSInteger _idleAct, _idleIndex, _pointFeet[3], _mealTier, _hoverFoot, _lastLevel;
    NSUInteger _chartIndex, _chartBag[BSChartCount], _chartsLeft, _chartAngle;
    CFTimeInterval _idleStart, _nextIdle, _mealAt, _ejectAt, _stageAt, _grandAt, _upgradeAt;
    NSPanel *_meteorPanel;
    BSMeteorTrack _meteorTracks[2];
    NSPoint _meteorOrigin, _meteorLive;
    CGFloat _meteorImpact;
    NSInteger _meteorPattern, _meteorCount;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _legLayout = 1;
    _activeLeg = -1;
    _start = CACurrentMediaTime();
    _lastDraw = _start;
    _idleAct = -1;
    _nextIdle = _start + 5;
    _stageOpacity = _stageScale = 1;
    _mealAt = _ejectAt = _stageAt = _grandAt = _upgradeAt = -INFINITY;
    _lastLevel = -1;
    _meteorPattern = -1;
    _chartIndex = NSNotFound;
    for (NSUInteger i = 0; i < BSChartCount; ++i) _chartBag[i] = i;
    for (NSInteger i = 0; i < 3; ++i) _pointFeet[i] = -1;
    _hoverFoot = -1;
    [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    self.wantsLayer = YES;
    self.layer.opaque = NO;

    CGMutablePathRef heart = CGPathCreateMutable();
    CGPathMoveToPoint(heart, NULL, 0, -12);
    CGPathAddCurveToPoint(heart, NULL, -12, -33, -33, -30, -38, -12);
    CGPathAddCurveToPoint(heart, NULL, -46, 9, -20, 22, 0, 40);
    CGPathAddCurveToPoint(heart, NULL, 17, 23, 43, 9, 39, -12);
    CGPathAddCurveToPoint(heart, NULL, 35, -31, 13, -34, 0, -12);
    CGPathCloseSubpath(heart);
    _heart = heart;

    CGMutablePathRef star = CGPathCreateMutable();
    CGPathMoveToPoint(star, NULL, 0, -1);
    CGPathAddQuadCurveToPoint(star, NULL, .07, -.1, .85, 0);
    CGPathAddQuadCurveToPoint(star, NULL, .07, .09, 0, 1);
    CGPathAddQuadCurveToPoint(star, NULL, -.07, .1, -.85, 0);
    CGPathAddQuadCurveToPoint(star, NULL, -.07, -.1, 0, -1);
    CGPathCloseSubpath(star);
    _star = star;

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGFloat colors[] = {.39, .91, 1, .71, .10, .52, .91, .22, .08, .36, .84, 0};
    CGFloat stops[] = {0, .44, 1};
    _aura = CGGradientCreateWithColorComponents(rgb, colors, stops, 3);
    NSURL *url = [NSBundle.mainBundle URLForResource:@"legs" withExtension:@"png"];
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL) : NULL;
    if (source) {
        CGImageRef atlas = CGImageSourceCreateImageAtIndex(source, 0, NULL);
        if (atlas) {
            size_t width = CGImageGetWidth(atlas), height = CGImageGetHeight(atlas);
            _atlasStride = width * 4;
            NSMutableData *pixels = [NSMutableData dataWithLength:_atlasStride * height];
            CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, _atlasStride,
                rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            if (bitmap) {
                // Draw in the bitmap's native coordinates so its first row is the atlas top row.
                CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), atlas);
                _atlasPixels = pixels;
                CGContextRelease(bitmap);
            }
            for (NSInteger i = 0; i < BSLegCount; i++) {
                BSLeg leg = Legs[i];
                _sprites[i] = CGImageCreateWithImageInRect(atlas, CGRectMake(leg.sx, leg.sy, leg.sw, leg.sh));
                NSPoint ray = NSMakePoint(cos(leg.bearing), sin(leg.bearing));
                _toes[i] = Scale(ray, leg.radius);
                if (!_atlasPixels) continue;
                const uint8_t *alpha = _atlasPixels.bytes;
                CGFloat best = -INFINITY;
                NSPoint tip = NSZeroPoint;
                NSUInteger samples = 0;
                for (int y = 0; y < leg.sh; ++y) for (int x = 0; x < leg.sw; ++x) {
                    if (alpha[(leg.sy + y) * _atlasStride + (leg.sx + x) * 4 + 3] < 128) continue;
                    NSPoint point = NSMakePoint(leg.x - leg.hipX + leg.w * x / leg.sw,
                                               leg.y - leg.hipY + leg.h * y / leg.sh);
                    CGFloat projection = point.x * ray.x + point.y * ray.y;
                    if (projection < best - 1.7) continue;
                    if (projection > best + 1.7) { tip = NSZeroPoint; samples = 0; }
                    best = fmax(best, projection);
                    tip = Add(tip, point);
                    ++samples;
                }
                if (samples) _toes[i] = Scale(tip, 1.0 / samples);
            }
            CGImageRelease(atlas);
        }
        CFRelease(source);
    }
    NSURL *galaxyURL = [NSBundle.mainBundle URLForResource:@"galaxy-disc" withExtension:@"png"];
    CGImageSourceRef galaxySource = galaxyURL ? CGImageSourceCreateWithURL((__bridge CFURLRef)galaxyURL, NULL) : NULL;
    if (galaxySource) {
        _galaxy = CGImageSourceCreateImageAtIndex(galaxySource, 0, NULL);
        CFRelease(galaxySource);
    }
    CGColorSpaceRelease(rgb);
    return self;
}

- (void)dealloc {
    if (_meteorPanel.parentWindow) [_meteorPanel.parentWindow removeChildWindow:_meteorPanel];
    [_meteorPanel orderOut:nil];
    for (NSInteger i = 0; i < BSLegCount; i++) {
        if (_sprites[i]) CGImageRelease(_sprites[i]);
    }
    CGPathRelease(_heart);
    CGPathRelease(_star);
    CGGradientRelease(_aura);
    if (_galaxy) CGImageRelease(_galaxy);
}

- (BOOL)isFlipped { return YES; }
- (BOOL)idleActActive { return _idleAct >= 0; }

- (NSArray<NSNumber *> *)activeFeet {
    NSInteger first = self.legLayout == 2 ? 26 : 0;
    NSMutableArray<NSNumber *> *feet = [NSMutableArray arrayWithCapacity:26];
    for (NSInteger i = first; i < first + 26; ++i) [feet addObject:@(i)];
    return feet;
}

- (void)selectChart {
    BOOL first = _chartIndex == NSNotFound;
    if (!_chartsLeft) _chartsLeft = BSChartCount;
    NSUInteger index = arc4random_uniform((uint32_t)_chartsLeft);
    if (_chartsLeft == BSChartCount && !first) {
        // The last draw of the previous bag occupies its first slot.
        index = 1 + arc4random_uniform(BSChartCount - 1);
    }
    _chartIndex = _chartBag[index];
    _chartBag[index] = _chartBag[--_chartsLeft];
    _chartBag[_chartsLeft] = _chartIndex;
    _chartAngle = (_chartAngle + (first ? arc4random_uniform(8) : 2 + arc4random_uniform(5))) % 8;
}

- (void)prepareMeteor {
    _meteorPattern = (_meteorPattern + 1 + arc4random_uniform(_meteorPattern < 0 ? 4 : 3)) % 4;
    _meteorCount = _meteorPattern == 2 ? 2 : 1;
    CGFloat headingAngle = (23 + arc4random_uniform(19)) * M_PI / 180;
    CGPoint center = [self.window convertPointToScreen:[self convertPoint:self.heartCenter toView:nil]];
    _meteorOrigin = center;
    NSRect screen = (self.window.screen ?: NSScreen.mainScreen).frame;
    CGFloat unit = NSWidth(self.bounds) / 360;
    CGFloat least = INFINITY;
    for (NSUInteger i = 0; i < 8; ++i) {
        CGPoint heading = NSMakePoint(_idleDirection.x * (i & 2 ? -1 : 1) * cos(headingAngle),
                                      (i & 4 ? -1 : 1) * sin(headingAngle));
        BSMeteorTrack candidate = MeteorTrack(_meteorPattern, heading, i & 1 ? -1 : 1, NO);
        CGFloat excess = 0;
        for (NSInteger sample = 0; sample <= 24; ++sample) {
            CGPoint point = MeteorPosition(&candidate, candidate.impact * sample / 24);
            CGFloat x = center.x + point.x * unit, y = center.y - point.y * unit;
            excess += fmax(0, NSMinX(screen) + 12 - x) + fmax(0, x - NSMaxX(screen) + 12);
            excess += fmax(0, NSMinY(screen) + 12 - y) + fmax(0, y - NSMaxY(screen) + 12);
        }
        if (excess >= least) continue;
        least = excess;
        _meteorTracks[0] = candidate;
        _meteorTracks[1] = MeteorTrack(_meteorPattern, heading, i & 1 ? 1 : -1, YES);
        if (excess == 0) break;
    }
    _meteorImpact = _meteorTracks[_meteorCount - 1].impact;
    CGPoint approach = MeteorPosition(&_meteorTracks[0], _meteorTracks[0].impact - .07);
    _idleDirection = Scale(approach, 1 / fmax(1, hypot(approach.x, approach.y)));
}

- (void)updateMeteorOverlay {
    BOOL active = self.window.isVisible && _idleAct == BSMeteor && _idleAge < _meteorImpact + .125;
    if (!active) {
        if (_meteorPanel.parentWindow) [_meteorPanel.parentWindow removeChildWindow:_meteorPanel];
        [_meteorPanel orderOut:nil];
        _meteorPanel = nil;
        return;
    }
    CGFloat unit = NSWidth(self.bounds) / 360;
    CGFloat extent = 550 * unit;
    CGPoint middle = [self.window convertPointToScreen:[self convertPoint:self.heartCenter toView:nil]];
    _meteorLive = middle;
    NSRect frame = NSMakeRect(middle.x - extent, middle.y - extent, 2 * extent, 2 * extent);
    if (!_meteorPanel) {
        _meteorPanel = [[NSPanel alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        _meteorPanel.opaque = NO;
        _meteorPanel.backgroundColor = NSColor.clearColor;
        _meteorPanel.hasShadow = NO;
        _meteorPanel.ignoresMouseEvents = YES;
        _meteorPanel.hidesOnDeactivate = NO;
        _meteorPanel.animationBehavior = NSWindowAnimationBehaviorNone;
        BSMeteorView *view = [[BSMeteorView alloc] initWithFrame:NSMakeRect(0, 0, 2 * extent, 2 * extent)];
        __weak BSPetView *owner = self;
        view.paint = ^(CGContextRef context) { [owner drawMeteorInContext:context]; };
        _meteorPanel.contentView = view;
        [self.window addChildWindow:_meteorPanel ordered:NSWindowAbove];
    } else {
        [_meteorPanel setFrame:frame display:NO];
    }
    _meteorPanel.contentView.needsDisplay = YES;
}

- (void)drawMeteorInContext:(CGContextRef)context {
    if (!_meteorPanel) return;
    NSRect bounds = _meteorPanel.contentView.bounds;
    CGFloat unit = NSWidth(bounds) / 1100;
    NSRect frame = _meteorPanel.frame;
    NSPoint anchor = NSMakePoint((_meteorOrigin.x - NSMidX(frame)) / unit, (NSMidY(frame) - _meteorOrigin.y) / unit);
    NSPoint live = NSMakePoint((_meteorLive.x - NSMidX(frame)) / unit, (NSMidY(frame) - _meteorLive.y) / unit);
    CGContextTranslateCTM(context, NSMidX(bounds), NSMidY(bounds));
    CGContextScaleCTM(context, unit, unit);
    for (NSInteger i = 0; i < _meteorCount; ++i) {
        BSMeteorTrack *track = &_meteorTracks[i];
        if (_idleAge < track->start || _idleAge >= track->impact + .125) continue;
        CGFloat intensity = _idleWeight * (i == 0 ? 1 : .54);
        CGFloat age = fmin(_idleAge, track->impact);
        CGFloat tether = 1 - Ease((age - track->turn) / (track->impact - track->turn));
        CGPoint head = Add(MeteorPosition(track, age), Add(Scale(anchor, tether), Scale(live, 1 - tether)));
        CGPoint prior = head;
        for (NSInteger segment = 1; segment <= 14; ++segment) {
            CGFloat sampleAge = age - segment * .009;
            CGFloat life = intensity * (1 - Clamp((_idleAge - sampleAge) / .125));
            if (sampleAge < track->start || life <= 0) break;
            CGFloat sampleTether = 1 - Ease((sampleAge - track->turn) / (track->impact - track->turn));
            CGPoint sample = Add(MeteorPosition(track, sampleAge), Add(Scale(anchor, sampleTether), Scale(live, 1 - sampleTether)));
            CGContextSetLineWidth(context, .48 + 3.6 * life);
            CGContextSetRGBStrokeColor(context, .51 + .32 * life, .88, 1, life * .8);
            CGContextMoveToPoint(context, prior.x, prior.y);
            CGContextAddLineToPoint(context, sample.x, sample.y);
            CGContextStrokePath(context);
            prior = sample;
        }
        if (_idleAge < track->impact) {
            CGContextSetRGBFillColor(context, .86, .99, 1, intensity);
            Starburst(context, head, i == 0 ? 6.8 : 4.1, 0, 4);
        }
    }
}

- (void)advancePose:(CFTimeInterval)now {
    CGFloat dt = fmin(.08, now - _lastDraw);
    CGFloat smooth = 1 - exp(-dt * 8);
    if (self.level > _lastLevel && _lastLevel >= 0) _upgradeAt = now;
    _lastLevel = self.level;
    NSPoint velocity = self.roaming ? self.roamVelocity : self.velocity;
    velocity = Scale(velocity, 1 / fmax(750, hypot(velocity.x, velocity.y)));
    _drawVelocity = Add(_drawVelocity, Scale(Add(velocity, Scale(_drawVelocity, -1)), smooth));
    _pressure += ((self.pressured ? 1 : 0) - _pressure) * smooth;
    NSPoint mouse = self.attentionPoint;
    if (NSEqualPoints(mouse, NSZeroPoint) && self.window) {
        NSRect mouseOnScreen = NSMakeRect(NSEvent.mouseLocation.x, NSEvent.mouseLocation.y, 0, 0);
        mouse = [self convertPoint:[self.window convertRectFromScreen:mouseOnScreen].origin fromView:nil];
    }
    NSPoint pointer = Add(mouse, Scale(self.heartCenter, -1));
    CGFloat distance = hypot(pointer.x, pointer.y);
    NSPoint heading = Scale(pointer, 1 / fmax(1, distance));
    NSPoint gaze = Scale(heading, Beat(distance, 55, 130, 310));
    _gaze = Add(_gaze, Scale(Add(gaze, Scale(_gaze, -1)), smooth));
    BOOL busy = self.fixedInPlace || self.insightActive || self.dragging || self.roaming || self.pressured ||
        _dragInside || self.resonanceCharge > 0 || [self gatherAt:now] > 0 || [self strikeAt:now] > 0 ||
        [self mealAt:now] > 0 || now - _grandAt < 1.2;
    if (_idleAct >= 0) {
        _idleAge = now - _idleStart;
        if (busy) _idleWeight = fmax(0, _idleWeight - dt / .28);
        if (_idleAge >= IdleDuration[_idleAct] || _idleWeight <= 0) {
            _idleAct = -1;
            _nextIdle = now + 3.5 + arc4random_uniform(4);
        }
    }
    if (_idleAct < 0 && !busy && now >= _nextIdle) {
        _idleAct = IdleOrder[_idleIndex % BSIdleCount];
        ++_idleIndex;
        _idleStart = now;
        _idleAge = 0;
        _idleWeight = 1;
        CGFloat side = arc4random_uniform(2) ? 1 : -1;
        _idleDirection = NSMakePoint(side, -.28);
        if (_idleAct == BSChart) [self selectChart];
        if (_idleAct == BSMeteor) [self prepareMeteor];
        for (NSInteger i = 0; i < 3; ++i) _pointFeet[i] = -1;
    }
    _idleOffset = NSZeroPoint;
    CGFloat t = _idleAge, w = _idleWeight, side = _idleDirection.x;
    switch (_idleAct) {
        case BSWind: _idleOffset = Scale(NSMakePoint(side * 16, -5), w * Beat(t, .55, .98, 2.85)); break;
        case BSMeteor: _idleOffset = Scale(_idleDirection, 15 * w * Beat(t - _meteorImpact + .34, .35, .5, 1.35)); break;
        case BSListen: _idleOffset = Scale(NSMakePoint(side * 6, -5), w * Beat(t, .6, 2.5, 3.75)); break;
        case BSPoint:
        case BSPointFan: {
            if (distance < 32 || distance > 300) heading = NSMakePoint(side, -.26);
            NSInteger first = self.legLayout == 2 ? 28 : 0;
            NSInteger lanes = _idleAct == BSPoint ? 1 : 3;
            for (NSInteger lane = 0; lane < lanes; ++lane) {
                CGFloat best = -INFINITY;
                NSInteger oldFoot = _pointFeet[lane];
                for (NSInteger i = first; i < (self.legLayout == 2 ? 52 : 26); ++i) {
                    if ((lane > 0 && i == _pointFeet[0]) || (lane > 1 && i == _pointFeet[1])) continue;
                    CGFloat score = cos(Legs[i].bearing) * heading.x + sin(Legs[i].bearing) * heading.y;
                    score += .005 * Legs[i].radius + (i == oldFoot ? .15 : 0) - 10 * _grip[i];
                    if (score > best) { best = score; _pointFeet[lane] = i; }
                }
            }
            _idleDirection = heading;
            if (lanes == 3) _idleOffset = Scale(heading, 7 * w * Beat(t, .7, 6.2, 8));
            break;
        }
        case BSFigureEight: {
            CGFloat phase = 2 * M_PI * Ease(t / 4.71), s = sin(phase);
            _idleOffset = Scale(NSMakePoint(-side * (22 * s + 7 * s * s), -13 * s + 7 * sin(2 * phase)), w);
            break;
        }
        case BSBow: _idleOffset.y = w * (20 * Beat(t - .32, .85, 1.23, 2.13) - 13 * Beat(t - 1.90, .65, .83, 2.09)); break;
        case BSGlide: {
            CGFloat phase = 2 * M_PI * Ease(t / 3.72);
            _idleOffset = Scale(NSMakePoint(side * 9 * (1 - cos(phase)), -7 * sin(phase)), w);
            break;
        }
        case BSProbe: _idleOffset.x = side * 10 * w * (Beat(t, .41, .53, 1.56) - .31 * Beat(t - 1.25, .37, .41, 1.3)); break;
        case BSDip: _idleOffset.y = w * (15 * Beat(t, .81, 1.18, 2.73) - 2.5 * Beat(t - 2.34, .43, .53, 1.05)); break;
        case BSBank: _idleOffset.x = side * 16 * w * Beat(t - .28, .99, 1.43, 2.88); break;
        case BSSag: {
            CGFloat fall = Clamp((t - .35) / .28), brake = Clamp((t - .63) / .14);
            CGFloat drop = -.08 * Ease(t / .22) + .72 * fall * fall + .36 * brake * (2 - brake)
                - .14 * Ease((t - .77) / .37) - .86 * Ease((t - 1.22) / 1.55);
            _idleOffset = Scale(NSMakePoint(side * 10, 36), w * drop);
            break;
        }
    }
    CGFloat stageAge = now - _stageAt;
    CGFloat duration = _blink ? .27 : (_stageAppearing ? 1.52 : 1.16);
    CGFloat stage = Ease(stageAge / duration);
    _stageOpacity = _stageBeginningOpacity + ((_stageAppearing ? 1 : 0) - _stageBeginningOpacity) * stage;
    if (!isfinite(_stageAt)) _stageOpacity = 1;
    _stageScale = .72 + .28 * _stageOpacity;
}

- (CGAffineTransform)bodyTransform:(CFTimeInterval)now {
    CGRect bounds = self.bounds;
    CGFloat t = now - _start;
    CGFloat unit = fmin(CGRectGetWidth(bounds), CGRectGetHeight(bounds)) / 360;
    CGFloat still = _idleAct == BSListen ? _idleWeight * Beat(_idleAge, .48, 2.85, 3.75) : 0;
    CGFloat bob = (1 - .86 * still) * (1 - .65 * _pressure);
    CGFloat blinkTravel = _blink ? (1 - _stageOpacity) * (_stageAppearing ? -24 : 24) : 0;
    CGAffineTransform body = CGAffineTransformMakeTranslation(
        CGRectGetMidX(bounds) + unit * (_idleOffset.x + 2 * sin(t * .91) * bob + self.blinkHeading.x * blinkTravel),
        CGRectGetMidY(bounds) + unit * (_idleOffset.y + 5 * sin(t * 1.18) * bob + 9 * _pressure + self.blinkHeading.y * blinkTravel));
    body = CGAffineTransformRotate(body, -.07 * _drawVelocity.x + .004 * _idleOffset.x);
    return CGAffineTransformScale(body, unit * _stageScale, unit * _stageScale);
}

- (NSPoint)heartCenter {
    return CGPointApplyAffineTransform(CGPointZero, [self bodyTransform:_lastDraw]);
}

- (CGFloat)gatherAt:(CFTimeInterval)now {
    CGFloat age = now - _coreAction;
    return _release > 0 && age < _release ? Ease(age / _release) : 0;
}

- (CGFloat)strikeAt:(CFTimeInterval)now {
    CGFloat age = now - _coreAction - _release;
    return _duration > 0 && age >= 0 && age < _duration ? exp(-age * 5.2) * (1 - Ease(age / _duration)) : 0;
}

- (CGFloat)insightPulseAt:(CFTimeInterval)now {
    return self.insightActive ? .5 - .5 * cos((now - _start) * 3.49) : 0;
}

- (CGFloat)mealAt:(CFTimeInterval)now {
    CGFloat age = now - _mealAt;
    return (.10 + .065 * _mealTier) * (Beat(age, .28, .35, .71) - .24 * Beat(age - .65, .16, .18, .47));
}

- (CGFloat)grandAt:(CFTimeInterval)now {
    return Beat(now - _grandAt, .15, .23, 1.18);
}

- (CGAffineTransform)heartTransform:(CFTimeInterval)now {
    CGFloat t = now - _start;
    CGFloat gather = fmax([self gatherAt:now], .72 * Clamp(self.resonanceCharge));
    CGFloat size = (self.legLayout == 2 ? .8 : 1) *
        (1 + .016 * sin(t * 2.1) + [self strikeAt:now] * .26 + [self insightPulseAt:now] * .035 +
         .10 * gather + [self mealAt:now] - .12 * _pressure + .14 * [self grandAt:now]);
    CGFloat look = _idleAct == BSListen ? _idleDirection.x * .17 * Beat(_idleAge - .6, .58, 2.18, 3.06) * _idleWeight : 0;
    CGFloat compression = _idleAct == BSDip ? .007 * _idleOffset.y : 0;
    size *= 1 - compression;
    CGFloat tilt = .026 * sin(t * .94) + _drawVelocity.x * .09 + .06 * _gaze.x + look;
    return CGAffineTransformScale(CGAffineTransformMakeRotation(tilt), size * (1 - .075 * gather), size);
}

// The seam is fixed by the shear, so the knee can flex without separating the sprite.
- (CGAffineTransform)shinTransform:(NSInteger)i at:(CFTimeInterval)now {
    NSPoint toe = _toes[i];
    CGFloat length = hypot(toe.x, toe.y);
    if (length < 1) return CGAffineTransformIdentity;
    CGFloat x = toe.x / length, y = toe.y / length;
    CGFloat phase = (now - _start) * 1.7 + i * 2.399963;
    CGFloat gazeTurn = _gaze.x * -y + _gaze.y * x;
    CGFloat flex = .024 * sin(phase) + .16 * gazeTurn + (i % 2 ? .19 : -.19) * _pressure;
    flex += .26 * _grip[i] - .17 * [self grandAt:now] * (i % 2 ? 1 : -1);
    CGFloat knee = length * .51;
    return CGAffineTransformMake(1 - flex * y * x, flex * x * x, -flex * y * y,
                                 1 + flex * x * y, flex * knee * y, -flex * knee * x);
}

- (CGAffineTransform)legTransform:(NSInteger)i at:(CFTimeInterval)now {
    BSLeg leg = Legs[i];
    CGFloat t = now - _start, phase = i * 2.399963, age = now - _legAction;
    CGFloat tap = i == _activeLeg ? Ease(age / .11) * (1 - Ease((age - .11) / .49)) : 0;
    CGFloat sway = (.024 * sin(t * 1.47 + phase) + .016 * sin(t * 2.38 - phase)) *
        (self.legLayout == 2 && leg.radius < 45 ? .3 : 1);
    CGFloat releaseAge = now - _coreAction - _release;
    CGFloat fold = releaseAge < 0 ? [self gatherAt:now] : 1 - Ease(releaseAge / .13);
    fold = fmax(fold, .72 * Clamp(self.resonanceCharge)) + (_dragInside ? .09 : 0);
    CGFloat unfold = Ease(releaseAge / .13) * (1 - Ease((releaseAge - .13) / .67));
    CGFloat radialPull = _drawVelocity.x * cos(leg.bearing) + _drawVelocity.y * sin(leg.bearing);
    CGFloat tangentialPull = _drawVelocity.x * sin(leg.bearing) - _drawVelocity.y * cos(leg.bearing);
    CGFloat angle = sway + .15 * tangentialPull + tap * .18 + ((i % 2) - .5) * (fold - unfold) * .23
        + .06 * (_gaze.x * sin(leg.bearing) - _gaze.y * cos(leg.bearing))
        + ((i % 2) - .5) * .44 * _pressure;
    CGFloat reach = 1 - fold * (.25 + (i % 4) * .013) + unfold * (.23 + (i % 3) * .035)
        - .28 * tap - .13 * radialPull - .46 * _pressure + .55 * [self grandAt:now] + [self mealAt:now] * .30;
    if (self.roaming) {
        CGFloat speed = hypot(self.roamVelocity.x, self.roamVelocity.y);
        CGFloat drive = Clamp(speed / 48);
        CGFloat heading = (self.roamVelocity.x * cos(leg.bearing) + self.roamVelocity.y * sin(leg.bearing)) / fmax(1, speed);
        reach += drive * (heading * .20 + .065 * sin(t * 4.5 - heading * 2.4));
        angle += drive * .13 * sin(t * 4.5 - phase);
    }
    CGFloat ageIdle = _idleAge, w = _idleWeight, side = _idleDirection.x;
    CGFloat along = cos(leg.bearing) * side + sin(leg.bearing) * _idleDirection.y;
    CGFloat motion = 0;
    switch (_idleAct) {
        case BSWind:
            motion = w * Beat(ageIdle - .32 * (1 + along), .40, .67, 1.75);
            angle += side * .34 * motion;
            reach -= .18 * motion * along;
            break;
        case BSMeteor:
            motion = w * Beat(ageIdle - _meteorImpact + .32, .26, .61, 1.35);
            reach += .35 * fmax(0, along) * motion;
            angle += .16 * side * motion;
            break;
        case BSChart: reach -= .19 * w * Beat(ageIdle - .14 * (i % 4), .5, 2.0, 2.8); break;
        case BSPoint:
        case BSPointFan:
            if (_pointFeet[0] == i || (_idleAct == BSPointFan && (_pointFeet[1] == i || _pointFeet[2] == i))) {
                CGFloat aim = atan2(_idleDirection.y, _idleDirection.x) - atan2(_toes[i].y, _toes[i].x);
                CGFloat end = IdleDuration[_idleAct];
                motion = w * Beat(ageIdle, .48, end - 1.45, end);
                if (_idleAct == BSPointFan) aim += (_pointFeet[0] == i ? -.16 : _pointFeet[1] == i ? .14 : 0);
                angle += remainder(aim, 2 * M_PI) * motion;
                reach += .26 * motion;
            }
            break;
        case BSFigureEight:
            angle += .012 * _idleOffset.y * cos(leg.bearing);
            reach += .009 * _idleOffset.x * sin(leg.bearing);
            break;
        case BSFan:
            motion = w * Beat(ageIdle - .08 * (i % 5), .57, 1.65, 2.87) * fmax(0, along);
            angle -= .35 * sin(leg.bearing) * side * motion;
            reach += .24 * motion;
            break;
        case BSBow: reach -= _idleOffset.y * .012 * sin(leg.bearing); break;
        case BSCurl:
            motion = w * Beat(ageIdle - (leg.bearing + M_PI) * .29, .31, .47, 1.21);
            angle += side * .48 * motion;
            reach -= .31 * motion;
            break;
        case BSGlide: angle -= .015 * _idleOffset.x; break;
        case BSProbe:
            reach += .29 * fmax(0, along) * w * Beat(ageIdle - .2, .43, .9, 2.0);
            break;
        case BSBank: angle -= .019 * _idleOffset.x * (.45 + .55 * fabs(along)); break;
        case BSDip:
        case BSSag: reach -= .008 * _idleOffset.y * sin(leg.bearing); break;
        case BSUnfurl:
            motion = w * Beat(ageIdle - .55 * (1 + along), .41, .67, 2);
            reach += .27 * motion;
            angle += side * .24 * motion;
            break;
    }
    NSPoint hip = NSMakePoint(leg.hipX, leg.hipY + 2 * sin(t * 1.27 + phase));
    NSPoint toe = CGPointApplyAffineTransform(_toes[i], [self shinTransform:i at:now]);
    CGFloat grip = fmax(_grip[i], i == _hoverFoot ? .65 : 0);
    CGFloat width = reach * (1 - .22 * grip);
    if (grip > 0 && _gripTargetValid[i]) {
        NSPoint target = CGPointApplyAffineTransform(_gripTarget[i], CGAffineTransformInvert([self bodyTransform:now]));
        NSPoint offset = Add(target, Scale(hip, -1));
        CGFloat tipLength = hypot(toe.x, toe.y);
        CGFloat aim = atan2(offset.y, offset.x) - atan2(toe.y, toe.x);
        CGFloat targetReach = fmax(.24, fmin(1.95, hypot(offset.x, offset.y) / fmax(1, tipLength)));
        angle += grip * remainder(aim - angle, 2 * M_PI);
        reach += grip * (targetReach - reach);
        width = reach;
    } else if (grip > 0) {
        angle += .22 * grip * (sin(leg.bearing) < 0 ? -1 : 1);
        reach *= 1 - .19 * grip;
    }
    CGAffineTransform transform = CGAffineTransformMakeTranslation(hip.x, hip.y);
    return CGAffineTransformScale(CGAffineTransformRotate(transform, angle), width, reach);
}

- (NSPoint)footTip:(NSInteger)foot {
    if (foot < 0 || foot >= BSLegCount) return self.heartCenter;
    NSPoint tip = CGPointApplyAffineTransform(_toes[foot], [self shinTransform:foot at:_lastDraw]);
    tip = CGPointApplyAffineTransform(tip, [self legTransform:foot at:_lastDraw]);
    return CGPointApplyAffineTransform(tip, [self bodyTransform:_lastDraw]);
}

- (void)setGripForFoot:(NSInteger)foot progress:(CGFloat)progress attached:(BOOL)attached {
    if (foot < 0 || foot >= BSLegCount) return;
    _grip[foot] = fmax(Clamp(progress), attached ? 1 : 0);
    _gripTargetValid[foot] = NO;
}

- (void)setGripForFoot:(NSInteger)foot target:(NSPoint)target progress:(CGFloat)progress attached:(BOOL)attached {
    if (foot < 0 || foot >= BSLegCount) return;
    [self setGripForFoot:foot progress:progress attached:attached];
    _gripTarget[foot] = target;
    _gripTargetValid[foot] = YES;
}

- (void)drawLegSprite:(NSInteger)i in:(CGContextRef)context {
    BSLeg leg = Legs[i];
    CGContextSaveGState(context);
    // Restore image coordinates inside the flipped view so the top-row alpha test matches.
    CGContextTranslateCTM(context, leg.x - leg.hipX, leg.y - leg.hipY + leg.h);
    CGContextScaleCTM(context, 1, -1);
    CGContextDrawImage(context, CGRectMake(0, 0, leg.w, leg.h), _sprites[i]);
    CGContextRestoreGState(context);
}

- (void)drawLeg:(NSInteger)i at:(CFTimeInterval)now in:(CGContextRef)context {
    if (!_sprites[i]) return;
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self legTransform:i at:now]);
    NSPoint toe = _toes[i];
    CGFloat length = hypot(toe.x, toe.y);
    if (length < 1) {
        [self drawLegSprite:i in:context];
        CGContextRestoreGState(context);
        return;
    }
    CGFloat bearing = atan2(toe.y, toe.x), seam = length * .51;
    // Clip in knee coordinates while applying the shared radial transform at the hip.
    for (NSInteger shin = 0; shin <= 1; ++shin) {
        CGContextSaveGState(context);
        CGContextRotateCTM(context, bearing);
        CGContextClipToRect(context, CGRectMake(shin ? seam : -256, -256, shin ? 256 : seam + 256.4, 512));
        CGContextRotateCTM(context, -bearing);
        if (shin) CGContextConcatCTM(context, [self shinTransform:i at:now]);
        [self drawLegSprite:i in:context];
        CGContextRestoreGState(context);
    }
    CGContextRestoreGState(context);
}

- (void)drawHeartAt:(CFTimeInterval)now in:(CGContextRef)context {
    CGFloat gather = fmax([self gatherAt:now], .72 * Clamp(self.resonanceCharge));
    CGFloat strike = [self strikeAt:now], pulse = [self insightPulseAt:now];
    CGFloat charge = Clamp(self.charge);
    CGFloat upgrade = Beat(now - _upgradeAt, .12, .24, 1.42);
    CGFloat flash = Clamp([self mealAt:now] * 1.9 + [self grandAt:now] * .5 + upgrade * .45 +
        (_idleAct == BSMeteor ? Beat(_idleAge - _meteorImpact - .12, .045, .09, .44) * _idleWeight : 0));
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self heartTransform:now]);
    CGContextSetAlpha(context, Clamp((.41 + gather * .24 + strike * .27 + pulse * .12 + flash +
                                  .26 * Clamp(self.resonanceCharge) + (_dragInside ? .18 : 0)) * (1 - .7 * _pressure)));
    CGContextDrawRadialGradient(context, _aura, CGPointZero, 0, CGPointZero, 73, 0);
    CGContextSetAlpha(context, 1);
    CGContextAddPath(context, _heart);
    CGContextSetRGBFillColor(context, .008, .024, .062, 1);
    CGContextFillPath(context);
    CGContextSaveGState(context);
    CGContextAddPath(context, _heart);
    CGContextClip(context);
    CGContextSetAlpha(context, .20 + .21 * gather + .20 * strike + .14 * pulse);
    CGContextDrawRadialGradient(context, _aura, CGPointZero, 0, CGPointZero, 53, 0);
    CGContextSetAlpha(context, 1);
    CGFloat t = now - _start;
    if (!self.starryCore) {
        for (NSInteger i = 0; i < 8; ++i) {
            CGFloat a = i * M_PI / 4 + t * .14;
            CGContextBeginPath(context);
            CGContextMoveToPoint(context, _gaze.x * 6, _gaze.y * 6);
            CGContextAddLineToPoint(context, cos(a - .33) * 52, sin(a - .33) * 41);
            CGContextAddLineToPoint(context, cos(a + .45) * 62, sin(a + .45) * 45);
            CGContextClosePath(context);
            CGContextSetRGBFillColor(context, .15, .60 + .04 * (i % 5), .98, .035 + .025 * (i % 4));
            CGContextFillPath(context);
        }
    } else if (_galaxy) {
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, _gaze.x * 3, 2 + _gaze.y * 3);
        CGContextRotateCTM(context, -.38 + .11 * sin(t * .64));
        CGContextSetBlendMode(context, kCGBlendModeScreen);
        CGContextSetAlpha(context, (.23 + .095 * self.level + .15 * gather) * (1 - .7 * _pressure));
        CGContextDrawImage(context, CGRectMake(-47, -15, 94, 30), _galaxy);
        CGContextRestoreGState(context);
    }
    for (NSInteger i = 0; i < (self.starryCore ? 31 : ceil(charge * 4)); i++) {
        CGFloat angle = i * 2.399963 + t * (.65 + (i % 3) * .19);
        CGFloat radius = self.starryCore ? 5 + (i * 23 % 38) : 13 + (i % 3) * 4;
        CGFloat size = 1 + (i % 4) * .32;
        CGContextSetRGBFillColor(context, .62, .95, 1, (.48 + .36 * sin(t * 1.7 + i)) * (1 - .55 * _pressure));
        CGContextFillEllipseInRect(context, CGRectMake(cos(angle) * radius, sin(angle) * radius, size, size));
    }
    CGContextRestoreGState(context);
    CGContextAddPath(context, _heart);
    CGContextSetLineWidth(context, 2 + (_dragInside ? 1 : 0));
    CGContextSetRGBStrokeColor(context, .43 + pulse * .34, .94 + pulse * .05, 1, 1 - .55 * _pressure);
    CGContextStrokePath(context);
    CGContextSetAlpha(context, .82 * (1 - .70 * _pressure));
    CGContextDrawRadialGradient(context, _aura, CGPointZero, 0, CGPointZero, 22 + 8 * pulse, 0);
    CGContextSetAlpha(context, 1 - .6 * _pressure);
    for (NSInteger i = 0; i < 3; ++i) {
        CGFloat upgradeAge = now - _upgradeAt;
        CGFloat reveal = i < self.level ? .48 : 0;
        CGFloat earned = i == self.level - 1 ? Beat(upgradeAge - .31, .12, .32, 1.11) : 0;
        CGFloat visibility = fmax(reveal, upgrade * .65);
        if (visibility <= 0) continue;
        CGPoint notch = NSMakePoint((i - 1) * 13.4, i == 1 ? 23 : 16);
        CGFloat sign = i == 1 ? -1 : 1;
        CGContextSetRGBStrokeColor(context, .28 + .67 * earned, .84 + .16 * earned, 1, visibility);
        CGContextSetRGBFillColor(context, .50 + .50 * earned, .85 + .15 * earned, 1, reveal * (.54 + earned));
        CGContextSetLineWidth(context, .75 + .95 * earned);
        CGContextMoveToPoint(context, notch.x, notch.y - 4.2 * sign);
        CGContextAddLineToPoint(context, notch.x + 4.85, notch.y + 4.2 * sign);
        CGContextAddLineToPoint(context, notch.x - 4.85, notch.y + 4.2 * sign);
        CGContextClosePath(context);
        CGContextDrawPath(context, kCGPathFillStroke);
    }
    CGFloat size = 11 + 3 * charge + 7 * pulse + 4 * gather + 5 * strike + 6 * flash;
    CGPoint center = Scale(_gaze, 6);
    CGContextTranslateCTM(context, center.x, center.y);
    CGContextScaleCTM(context, size, size);
    CGContextAddPath(context, _star);
    CGContextSetRGBFillColor(context, .73 + .24 * pulse, .97, 1, 1);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
}

- (void)drawStageEffectsAt:(CFTimeInterval)now context:(CGContextRef)context {
    CGFloat age = _idleAge, w = _idleWeight, side = _idleDirection.x;
    if (_idleAct == BSChart) {
        NSUInteger chart = _chartIndex;
        NSUInteger count = Charts[chart].count;
        NSUInteger lines = count - (Charts[chart].closesTo < 0 ? 1 : 0);
        CGFloat alpha = w * Beat(age, .30, 2.23, 3.3);
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, side * 18, -71);
        CGContextRotateCTM(context, _chartAngle * M_PI / 4);
        CGContextScaleCTM(context, 1.6, 1.6);
        for (NSUInteger i = 0; i < lines; ++i) {
            CGFloat progress = Ease((age - .12) * lines / 1.48 - i);
            NSUInteger from = i + 1 == count ? i : Charts[chart].from[i];
            NSUInteger to = i + 1 == count ? (NSUInteger)Charts[chart].closesTo : i + 1;
            CGPoint start = Charts[chart].stars[from], head = Charts[chart].stars[to];
            CGPoint end = Add(start, Scale(Add(head, Scale(start, -1)), progress));
            CGContextSetRGBStrokeColor(context, .52, .81, 1, alpha * .68);
            CGContextSetLineWidth(context, .68);
            CGContextMoveToPoint(context, start.x, start.y);
            CGContextAddLineToPoint(context, end.x, end.y);
            CGContextStrokePath(context);
            CGContextSetRGBFillColor(context, .78, .98, 1, alpha * progress);
            Starburst(context, end, 2.0, 0, 4);
        }
        CGContextRestoreGState(context);
    }
    if (_idleAct == BSRim || _idleAct == BSSlip || _idleAct == BSStardust) {
        CGFloat alpha = w * Beat(age, .24, 1.8, IdleDuration[_idleAct]);
        NSInteger particles = _idleAct == BSStardust ? 15 : 5;
        for (NSInteger i = 0; i < particles; ++i) {
            CGFloat progress = Clamp((age - i * .045) / 2.3);
            CGFloat angle = side * (2 * M_PI * progress + .15 * i);
            CGFloat radius = 44 + 2 * i;
            CGPoint point;
            if (_idleAct == BSStardust) {
                radius += 86 * progress;
                angle += i * 2.399963;
                point = NSMakePoint(radius * cos(angle), radius * sin(angle) - 15 * progress);
            } else if (_idleAct == BSSlip) {
                point = NSMakePoint(side * (135 - 268 * progress), 19 * sin(angle) - 12 + i * 2);
            } else {
                point = NSMakePoint(radius * cos(angle), radius * .82 * sin(angle));
            }
            CGContextSetRGBFillColor(context, .65, .90, 1, alpha / (1 + i * .13));
            Starburst(context, point, fmax(1.2, 4.0 - i * .24), angle, 4);
        }
    }
    CGFloat mealAge = now - _mealAt, ejectAge = now - _ejectAt, grandAge = now - _grandAt;
    CGFloat stageAge = now - _stageAt;
    CGFloat intake = Beat(mealAge + .18, .15, .25, .45);
    CGFloat eject = Beat(ejectAge, .08, .16, .86);
    CGFloat grand = Beat(grandAge, .08, .16, .89);
    CGFloat birth = _blink ? 0 : Beat(stageAge, .08, .19, .7);
    if (_blink && stageAge >= 0 && stageAge < .43) {
        CGFloat flare = Beat(stageAge, .055, .12, .43);
        CGFloat angle = atan2(self.blinkHeading.y, self.blinkHeading.x);
        CGContextSetRGBFillColor(context, .72, .92, 1, flare);
        Starburst(context, CGPointZero, 8 + 33 * flare, angle, 4);
    }
    CGFloat alpha = fmax(fmax(intake, eject), fmax(grand, birth));
    if (alpha > 0) {
        NSInteger count = intake > 0 ? 7 + 4 * _mealTier : 19;
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat angle = i * 2.399963 + .7 * Clamp(mealAge + .18);
            CGFloat distance = 33 + (i * 17 % 39);
            distance += 102 * Ease(ejectAge / .9) * (eject > 0) + 162 * Ease(grandAge / .9) * (grand > 0);
            if (intake > 0) distance *= 1 - .82 * Ease((mealAge + .18) / .50);
            if (birth > 0) distance *= _stageAppearing ? 1 - .58 * Ease(stageAge / .7) : 1 + Ease(stageAge / .7);
            CGContextSetRGBFillColor(context, .59, .89, 1, alpha * (.42 + .16 * (i % 4)));
            Starburst(context, NSMakePoint(cos(angle) * distance, sin(angle) * distance), 1.8 + .53 * (i % 5), angle, 4);
        }
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(context, dirtyRect);
    CFTimeInterval now = CACurrentMediaTime();
    [self advancePose:now];
    _lastDraw = now;
    [self updateMeteorOverlay];
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self bodyTransform:now]);
    CGContextSetAlpha(context, _stageOpacity);
    CGContextBeginTransparencyLayer(context, NULL);
    CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
    CGFloat t = now - _start, gather = fmax([self gatherAt:now], Clamp(self.resonanceCharge));
    CGFloat strike = [self strikeAt:now];
    BOOL chargeOrbit = self.level >= 2 && gather < .01 && strike < .01;
    NSInteger count = chargeOrbit ? 0 : (gather > 0 || strike > 0 ? 22 : 14);
    for (NSInteger i = 0; i < count; i++) {
        CGFloat phase = i * 2.399963;
        CGFloat angle = phase + t * (.05 + (i % 7) * .012) + gather * (.3 + i * .02);
        CGFloat radius = (84 + i * 19 % 78) * (1 - gather * (.55 + i % 4 * .09)) + strike * 29;
        CGFloat blink = .5 + .5 * sin(t * (1.1 + i % 5 * .29) + phase);
        CGFloat diameter = 1.4 + .48 * (i % 5);
        CGContextSetRGBFillColor(context, .59, .89, 1, (.18 + gather * .63 + strike * .26) * (.42 + blink * .58));
        CGContextFillEllipseInRect(context, CGRectMake(cos(angle) * radius, sin(angle) * radius * .82, diameter, diameter));
    }
    BOOL pedestal = self.legLayout == 2;
    for (NSInteger i = pedestal ? 28 : 0; i < (pedestal ? 52 : 26); i++) [self drawLeg:i at:now in:context];
    [self drawHeartAt:now in:context];
    if (pedestal) {
        [self drawLeg:26 at:now in:context];
        [self drawLeg:27 at:now in:context];
    }
    if (chargeOrbit) {
        for (NSInteger lane = 0; lane < MIN(2, self.level - 1); ++lane) {
            CGContextSaveGState(context);
            CGContextRotateCTM(context, (lane ? .66 : -.4) + .08 * sin(t * .14 + lane));
            NSInteger motes = lane ? 5 : 6;
            for (NSInteger i = 0; i < motes; ++i) {
                if ((lane == 0 && (i == 3 || i == 5)) || (lane == 1 && (i == 0 || i == 2))) continue;
                CGFloat angle = .19 * t * (lane ? -1 : 1) + 2 * M_PI * i / motes;
                CGPoint position = NSMakePoint(cos(angle) * (lane ? 104 : 122), sin(angle) * (lane ? 81 : 70));
                BOOL brightStar = self.level == 3 && lane == 0 && (i == 1 || i == 4);
                CGFloat flash = brightStar ? Beat(fmod(t + (i == 4 ? 5.5 : 0), 11), .17, .17, .50) : 0;
                flash *= flash;
                CGContextSetRGBFillColor(context, .46 + .54 * flash, .83 + .17 * flash, 1, (brightStar ? .74 + .26 * flash : .48));
                Starburst(context, position, brightStar ? 12 + 8 * flash : 3.5, angle * .15, brightStar ? 8 : 4);
            }
            CGContextRestoreGState(context);
        }
    }
    CGContextEndTransparencyLayer(context);
    [self drawStageEffectsAt:now context:context];
    CGContextRestoreGState(context);
    [self.orbitShelf drawInView:self heart:self.heartCenter];
}

- (BOOL)heartAtPoint:(NSPoint)point {
    if (NSIsEmptyRect(self.bounds)) return NO;
    CGPoint body = CGPointApplyAffineTransform(point, CGAffineTransformInvert([self bodyTransform:_lastDraw]));
    return CGPathContainsPoint(_heart, NULL,
        CGPointApplyAffineTransform(body, CGAffineTransformInvert([self heartTransform:_lastDraw])), false);
}

- (NSInteger)partAtPoint:(NSPoint)point {
    if (_stageOpacity < .10 || !NSPointInRect(point, self.bounds)) return -2;
    if ([self heartAtPoint:point]) return -1;
    if (!_atlasPixels) return -2;
    CGPoint body = CGPointApplyAffineTransform(point, CGAffineTransformInvert([self bodyTransform:_lastDraw]));
    BOOL pedestal = self.legLayout == 2;
    const uint8_t *pixels = _atlasPixels.bytes;
    for (NSInteger rank = 25; rank >= 0; rank--) {
        NSInteger i = pedestal ? 26 + (rank + 2) % 26 : rank;
        BSLeg leg = Legs[i];
        CGPoint local = CGPointApplyAffineTransform(body, CGAffineTransformInvert([self legTransform:i at:_lastDraw]));
        NSPoint toe = _toes[i];
        if (local.x * toe.x + local.y * toe.y >= .51 * (toe.x * toe.x + toe.y * toe.y)) {
            local = CGPointApplyAffineTransform(local, CGAffineTransformInvert([self shinTransform:i at:_lastDraw]));
        }
        CGFloat u = (local.x - leg.x + leg.hipX) / leg.w;
        CGFloat v = (local.y - leg.y + leg.hipY) / leg.h;
        if (u < 0 || u >= 1 || v < 0 || v >= 1) continue;
        size_t x = leg.sx + (size_t)(u * leg.sw), y = leg.sy + (size_t)(v * leg.sh);
        if (y * _atlasStride + x * 4 + 3 < _atlasPixels.length &&
            pixels[y * _atlasStride + x * 4 + 3] >= 36) return i;
    }
    return -2;
}

- (NSView *)hitTest:(NSPoint)point {
    NSPoint local = [self convertPoint:point fromView:self.superview];
    if (self.fileDragTracking && NSPointInRect(local, self.bounds)) return self;
    return [self interactiveAtPoint:local] ? self : nil;
}

- (BOOL)interactiveAtPoint:(NSPoint)point {
    return [self.orbitShelf hitAtPoint:point view:self heart:self.heartCenter] || [self partAtPoint:point] != -2;
}

- (void)reactToLeg:(NSInteger)leg {
    if (leg < 0 || leg >= BSLegCount) return;
    _legAction = CACurrentMediaTime();
    _activeLeg = leg;
}

- (void)reactToCoreWithStrength:(CGFloat)strength {
    _coreAction = CACurrentMediaTime();
    _release = strength <= .34 ? .55 : strength >= .75 ? 2.32 : 1.35;
    _duration = strength <= .34 ? 1 : strength >= .75 ? 1.68 : 1.30;
}

- (void)reactToAbsorption:(NSInteger)tier {
    _mealTier = MAX(1, MIN(4, tier));
    _mealAt = CACurrentMediaTime() + .18;
}

- (void)reactToEjection { _ejectAt = CACurrentMediaTime(); }
- (void)reactToGrandWave { _grandAt = CACurrentMediaTime(); }
- (void)reactToAppearance:(BOOL)appearing {
    _stageBeginningOpacity = !isfinite(_stageAt) && appearing ? 0 : _stageOpacity;
    _stageAppearing = appearing;
    _stageAt = CACurrentMediaTime();
    _blink = NO;
}
- (void)reactToBlink:(BOOL)appearing {
    [self reactToAppearance:appearing];
    _blink = YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event {
    if (![self.orbitShelf mouseDown:event inView:self heart:self.heartCenter]) [self.petDelegate petMouseDown:event];
}
- (void)mouseDragged:(NSEvent *)event {
    if (![self.orbitShelf mouseDragged:event inView:self heart:self.heartCenter]) [self.petDelegate petMouseDragged:event];
}
- (void)mouseUp:(NSEvent *)event {
    if (![self.orbitShelf mouseUp:event inView:self heart:self.heartCenter]) [self.petDelegate petMouseUp:event];
}
- (void)rightMouseDown:(NSEvent *)event { [self.petDelegate petRightMouseDown:event]; }

- (NSArray<NSURL *> *)filesFromDrag:(id<NSDraggingInfo>)sender {
    return [sender.draggingPasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
}

- (NSDragOperation)updateFileDrag:(id<NSDraggingInfo>)sender {
    if (self.orbitShelf && sender.draggingSource == self.orbitShelf) return NSDragOperationNone;
    NSDragOperation allowed = sender.draggingSourceOperationMask;
    NSArray<NSURL *> *urls = [self filesFromDrag:sender];
    NSPoint point = [self convertPoint:sender.draggingLocation fromView:nil];
    _hoverFoot = -1;
    BOOL inside = urls.count && NSPointInRect(point, self.bounds);
    if (!inside) {
        if (_dragInside) [self endFileDrag];
        return NSDragOperationNone;
    }
    NSDragOperation operation = [self.orbitShelf fileDrag:sender inView:self heart:self.heartCenter];
    BOOL attracting = !self.orbitShelf.stagingArmed || operation != NSDragOperationNone;
    if (_dragInside != attracting) {
        _dragInside = attracting;
        [self.petDelegate petFileHoverChanged:attracting];
    }
    if (operation != NSDragOperationNone) return operation;
    if (self.orbitShelf.stagingArmed) return NSDragOperationNone;
    if (urls.count == 1 && ![self heartAtPoint:point]) {
        NSInteger foot = [self partAtPoint:point];
        if (foot >= 0 && [self.petDelegate petCanPinURL:urls.firstObject nearFoot:foot]) {
            _hoverFoot = foot;
            if (allowed & NSDragOperationCopy) return NSDragOperationCopy;
            if (allowed & NSDragOperationLink) return NSDragOperationLink;
            if (allowed & NSDragOperationGeneric) return NSDragOperationGeneric;
            _hoverFoot = -1;
        }
    }
    if (!self.orbitShelf && [self heartAtPoint:point]) {
        if (allowed & NSDragOperationGeneric) return NSDragOperationGeneric;
        if (allowed & NSDragOperationMove) return NSDragOperationMove;
    }
    return NSDragOperationNone;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender { return [self updateFileDrag:sender]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender { return [self updateFileDrag:sender]; }
- (void)endFileDrag {
    if (_dragInside) [self.petDelegate petFileHoverChanged:NO];
    _dragInside = NO;
    _hoverFoot = -1;
    [self.orbitShelf dragExited];
    self.needsDisplay = YES;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender { [self endFileDrag]; }
- (void)draggingEnded:(id<NSDraggingInfo>)sender { [self endFileDrag]; }

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    return [self updateFileDrag:sender] != NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    BOOL success = NO;
    if ([self updateFileDrag:sender] != NSDragOperationNone) {
        if (_hoverFoot >= 0) success = [self.petDelegate petPinURL:[self filesFromDrag:sender].firstObject nearFoot:_hoverFoot];
        else if (self.orbitShelf) success = [self.orbitShelf performFileDrop:sender inView:self heart:self.heartCenter];
        else success = [self.petDelegate petOfferFiles:[self filesFromDrag:sender]];
    }
    [self endFileDrag];
    return success;
}

@end
