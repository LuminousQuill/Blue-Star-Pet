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

typedef NS_ENUM(NSInteger, BSIdleAct) {
    BSWind, BSMeteor, BSListen, BSChart, BSPoint, BSFigureEight, BSFan, BSBow, BSCurl, BSGlide, BSIdleCount
};
static const CGFloat IdleDuration[] = {2.85, 3.2, 3.75, 3.3, 6.4, 5.2, 3.4, 4, 3.55, 4.2};
static const NSInteger IdleOrder[] = {BSWind, BSMeteor, BSListen, BSPoint, BSFigureEight, BSChart, BSFan, BSBow, BSCurl, BSGlide};

@implementation BSPetView {
    CGImageRef _sprites[BSLegCount];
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
    BOOL _gripTargetValid[BSLegCount], _stageAppearing, _blink;
    NSInteger _idleAct, _idleIndex, _pointFoot, _mealTier;
    CFTimeInterval _idleStart, _nextIdle, _mealAt, _ejectAt, _stageAt, _grandAt;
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
    _mealAt = _ejectAt = _stageAt = _grandAt = -INFINITY;
    _pointFoot = -1;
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
    CGColorSpaceRelease(rgb);
    return self;
}

- (void)dealloc {
    for (NSInteger i = 0; i < BSLegCount; i++) {
        if (_sprites[i]) CGImageRelease(_sprites[i]);
    }
    CGPathRelease(_heart);
    CGPathRelease(_star);
    CGGradientRelease(_aura);
}

- (BOOL)isFlipped { return YES; }

- (CGAffineTransform)bodyTransform:(CFTimeInterval)now {
    CGRect bounds = self.bounds;
    CGFloat t = now - _start;
    CGFloat unit = fmin(CGRectGetWidth(bounds), CGRectGetHeight(bounds)) / 360;
    return CGAffineTransformMake(unit, 0, 0, unit, CGRectGetMidX(bounds) + 2 * sin(t * .91) * unit,
                                 CGRectGetMidY(bounds) + 5 * sin(t * 1.18) * unit);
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

- (CGAffineTransform)heartTransform:(CFTimeInterval)now {
    CGFloat t = now - _start;
    CGFloat gather = [self gatherAt:now];
    CGFloat size = (self.legLayout == 2 ? .8 : 1) *
        (1 + .016 * sin(t * 2.1) + [self strikeAt:now] * .26 + [self insightPulseAt:now] * .035 + .10 * gather);
    CGFloat tilt = .026 * sin(t * .94) + _drawVelocity.x * .09;
    return CGAffineTransformScale(CGAffineTransformMakeRotation(tilt), size * (1 - .075 * gather), size);
}

- (CGAffineTransform)legTransform:(NSInteger)i at:(CFTimeInterval)now {
    BSLeg leg = Legs[i];
    CGFloat t = now - _start, phase = i * 2.399963, age = now - _legAction;
    CGFloat tap = i == _activeLeg ? Ease(age / .11) * (1 - Ease((age - .11) / .49)) : 0;
    CGFloat sway = (.024 * sin(t * 1.47 + phase) + .016 * sin(t * 2.38 - phase)) *
        (self.legLayout == 2 && leg.radius < 45 ? .3 : 1);
    CGFloat releaseAge = now - _coreAction - _release;
    CGFloat fold = releaseAge < 0 ? [self gatherAt:now] : 1 - Ease(releaseAge / .13);
    CGFloat unfold = Ease(releaseAge / .13) * (1 - Ease((releaseAge - .13) / .67));
    CGFloat radialPull = _drawVelocity.x * cos(leg.bearing) + _drawVelocity.y * sin(leg.bearing);
    CGFloat tangentialPull = _drawVelocity.x * sin(leg.bearing) - _drawVelocity.y * cos(leg.bearing);
    CGFloat reach = 1 - fold * (.25 + (i % 4) * .013) + unfold * (.23 + (i % 3) * .035)
        - .28 * tap - .075 * radialPull;
    CGAffineTransform transform = CGAffineTransformMakeTranslation(leg.hipX, leg.hipY + 2 * sin(t * 1.27 + phase));
    transform = CGAffineTransformRotate(transform, sway + .15 * tangentialPull + tap * .18
        + ((i % 2) - .5) * (fold - unfold) * .23);
    return CGAffineTransformScale(transform, reach, reach);
}

- (void)drawLeg:(NSInteger)i at:(CFTimeInterval)now in:(CGContextRef)context {
    if (!_sprites[i]) return;
    BSLeg leg = Legs[i];
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self legTransform:i at:now]);
    // Restore image coordinates inside the flipped view so the top-row alpha test matches.
    CGContextTranslateCTM(context, leg.x - leg.hipX, leg.y - leg.hipY + leg.h);
    CGContextScaleCTM(context, 1, -1);
    CGContextDrawImage(context, CGRectMake(0, 0, leg.w, leg.h), _sprites[i]);
    CGContextRestoreGState(context);
}

- (void)drawHeartAt:(CFTimeInterval)now in:(CGContextRef)context {
    CGFloat gather = [self gatherAt:now], strike = [self strikeAt:now], pulse = [self insightPulseAt:now];
    CGFloat charge = Clamp(self.charge);
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self heartTransform:now]);
    CGContextSetAlpha(context, .41 + gather * .24 + strike * .27 + pulse * .12 + (_dragInside ? .18 : 0));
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
    CGContextSetRGBFillColor(context, .62, .95, 1, .48);
    CGFloat t = now - _start;
    for (NSInteger i = 0; i < ceil(charge * 4); i++) {
        CGFloat angle = i * 2.399963 + t * (.65 + (i % 3) * .19);
        CGFloat radius = 13 + (i % 3) * 4;
        CGContextFillEllipseInRect(context, CGRectMake(cos(angle) * radius, sin(angle) * radius, 2, 2));
    }
    CGContextRestoreGState(context);
    CGContextAddPath(context, _heart);
    CGContextSetLineWidth(context, 2 + (_dragInside ? 1 : 0));
    CGContextSetRGBStrokeColor(context, .43 + pulse * .34, .94 + pulse * .05, 1, 1);
    CGContextStrokePath(context);
    CGContextSetAlpha(context, .82);
    CGContextDrawRadialGradient(context, _aura, CGPointZero, 0, CGPointZero, 22 + 8 * pulse, 0);
    CGContextSetAlpha(context, 1);
    CGFloat size = 11 + 3 * charge + 7 * pulse + 4 * gather + 5 * strike;
    CGContextScaleCTM(context, size, size);
    CGContextAddPath(context, _star);
    CGContextSetRGBFillColor(context, .73 + .24 * pulse, .97, 1, 1);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
}

- (void)drawRect:(NSRect)dirtyRect {
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(context, dirtyRect);
    CFTimeInterval now = CACurrentMediaTime();
    _lastDraw = now;
    NSPoint velocity = self.velocity;
    CGFloat velocityScale = 1 / fmax(750, hypot(velocity.x, velocity.y));
    _drawVelocity = NSMakePoint(velocity.x * velocityScale, velocity.y * velocityScale);
    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self bodyTransform:now]);
    CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
    CGFloat t = now - _start, gather = [self gatherAt:now], strike = [self strikeAt:now];
    NSInteger count = gather > 0 || strike > 0 ? 22 : 14;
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
    CGContextRestoreGState(context);
}

- (BOOL)heartAtPoint:(NSPoint)point {
    if (NSIsEmptyRect(self.bounds)) return NO;
    CGPoint body = CGPointApplyAffineTransform(point, CGAffineTransformInvert([self bodyTransform:_lastDraw]));
    return CGPathContainsPoint(_heart, NULL,
        CGPointApplyAffineTransform(body, CGAffineTransformInvert([self heartTransform:_lastDraw])), false);
}

- (NSInteger)partAtPoint:(NSPoint)point {
    if (!NSPointInRect(point, self.bounds)) return -2;
    if ([self heartAtPoint:point]) return -1;
    if (!_atlasPixels) return -2;
    CGPoint body = CGPointApplyAffineTransform(point, CGAffineTransformInvert([self bodyTransform:_lastDraw]));
    BOOL pedestal = self.legLayout == 2;
    const uint8_t *pixels = _atlasPixels.bytes;
    for (NSInteger rank = 25; rank >= 0; rank--) {
        NSInteger i = pedestal ? 26 + (rank + 2) % 26 : rank;
        BSLeg leg = Legs[i];
        CGPoint local = CGPointApplyAffineTransform(body, CGAffineTransformInvert([self legTransform:i at:_lastDraw]));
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
    return [self partAtPoint:local] == -2 ? nil : self;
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

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { [self.petDelegate petMouseDown:event]; }
- (void)mouseDragged:(NSEvent *)event { [self.petDelegate petMouseDragged:event]; }
- (void)mouseUp:(NSEvent *)event { [self.petDelegate petMouseUp:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self.petDelegate petRightMouseDown:event]; }

- (NSDragOperation)updateFileDrag:(id<NSDraggingInfo>)sender {
    NSDragOperation allowed = sender.draggingSourceOperationMask;
    NSDragOperation operation = NSDragOperationNone;
    if (allowed & NSDragOperationGeneric) {
        operation = NSDragOperationGeneric;
    } else if (allowed & NSDragOperationMove) {
        operation = NSDragOperationMove;
    }
    NSDictionary *options = @{NSPasteboardURLReadingFileURLsOnlyKey: @YES};
    BOOL overHeart = [self heartAtPoint:[self convertPoint:sender.draggingLocation fromView:nil]];
    _dragInside = operation != NSDragOperationNone && overHeart &&
        [sender.draggingPasteboard canReadObjectForClasses:@[NSURL.class] options:options];
    self.needsDisplay = YES;
    return _dragInside ? operation : NSDragOperationNone;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender { return [self updateFileDrag:sender]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender { return [self updateFileDrag:sender]; }
- (void)draggingExited:(id<NSDraggingInfo>)sender { _dragInside = NO; self.needsDisplay = YES; }

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    return [self updateFileDrag:sender] != NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    BOOL valid = [self updateFileDrag:sender] != NSDragOperationNone;
    _dragInside = NO;
    self.needsDisplay = YES;
    if (!valid) return NO;
    NSArray<NSURL *> *urls = [sender.draggingPasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    return urls.count > 0 && [self.petDelegate petOfferFiles:urls];
}

@end
