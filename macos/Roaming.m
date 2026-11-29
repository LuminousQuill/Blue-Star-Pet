#import "Roaming.h"
#import "PetView.h"
#include <math.h>

typedef NS_ENUM(NSUInteger, BSRoamStep) { BSRest, BSDrift, BSBlinkOut, BSBlinkIn };

static CGFloat Fraction(void) { return arc4random_uniform(65536) / 65536.0; }
static NSPoint Mix(NSPoint a, NSPoint b, CGFloat u) {
    return NSMakePoint(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u);
}
static NSPoint Fit(NSPoint point, NSRect work) {
    return NSMakePoint(fmax(NSMinX(work), fmin(NSMaxX(work), point.x)),
                       fmax(NSMinY(work), fmin(NSMaxY(work), point.y)));
}

@implementation BSRoaming {
    BSRoamStep _step;
    NSPoint _home, _from, _bend, _to;
    BOOL _hasHome;
    NSTimeInterval _last, _wait, _started, _duration;
    NSUInteger _cueBag[4], _cuesLeft;
    BOOL _hasPlayedCue;
    __weak BSPetView *_view;
}

- (instancetype)init {
    self = [super init];
    if (self) for (NSUInteger i = 0; i < 4; ++i) _cueBag[i] = i;
    return self;
}

- (NSString *)nextDriftCue {
    NSArray<NSString *> *cues = @[@"roam", @"roamecho", @"roamundertow", @"roamveil"];
    NSUInteger first = 0;
    if (!_cuesLeft) {
        _cuesLeft = cues.count;
        if (_hasPlayedCue) first = 1;
    }
    NSUInteger slot = first + arc4random_uniform((uint32_t)(_cuesLeft - first));
    NSUInteger index = _cueBag[slot];
    _cueBag[slot] = _cueBag[--_cuesLeft];
    _cueBag[_cuesLeft] = index;
    _hasPlayedCue = YES;
    return cues[index];
}

- (void)reset {
    if (_step == BSBlinkOut) [_view reactToBlink:YES];
    _view.roaming = NO;
    _view.roamVelocity = NSZeroPoint;
    _hasHome = NO;
    _last = 0;
    _step = BSRest;
}

- (void)beginAt:(NSTimeInterval)now window:(NSWindow *)window play:(void (^)(NSString *))play {
    NSRect frame = window.frame;
    CGFloat width = NSWidth(frame), height = NSHeight(frame);
    NSRect visible = (window.screen ?: NSScreen.mainScreen).visibleFrame;
    NSRect work = NSMakeRect(NSMinX(visible), NSMinY(visible), fmax(0, NSWidth(visible) - width),
                            fmax(0, NSHeight(visible) - height));
    _from = frame.origin;
    if (!_hasHome) { _home = Fit(_from, work); _hasHome = YES; }
    BOOL blink = arc4random_uniform(16) == 0;
    CGFloat horizontal = width * (blink ? 2 : .85), vertical = height * (blink ? 1.85 : .65);
    CGFloat left = fmax(NSMinX(work), fmin(_home.x - horizontal, _from.x));
    CGFloat bottom = fmax(NSMinY(work), fmin(_home.y - vertical, _from.y));
    CGFloat right = fmin(NSMaxX(work), fmax(_home.x + horizontal, _from.x));
    CGFloat top = fmin(NSMaxY(work), fmax(_home.y + vertical, _from.y));
    NSRect bounds = NSMakeRect(left, bottom, fmax(0, right - left), fmax(0, top - bottom));
    CGFloat distance = width * (blink ? 1.25 + .60 * Fraction() : .12 + .15 * Fraction());
    CGFloat angle = Fraction() * 2 * M_PI;
    _to = _from;
    CGFloat best = 0;
    for (NSUInteger i = 0; i < 8; ++i, angle += M_PI / 4) {
        NSPoint target = Fit(NSMakePoint(_from.x + cos(angle) * distance, _from.y + sin(angle) * distance), bounds);
        CGFloat length = hypot(target.x - _from.x, target.y - _from.y);
        if (length > best) { _to = target; best = length; }
        if (best >= distance * (blink ? .95 : .75)) break;
    }
    _wait = 12 + 16 * Fraction();
    if (best < 3 || (blink && best < width * .65)) return;
    NSPoint middle = Mix(_from, _to, .5);
    CGFloat bend = .42 * Fraction() - .21;
    _bend = Fit(NSMakePoint(middle.x - (_to.y - _from.y) * bend, middle.y + (_to.x - _from.x) * bend), bounds);
    _duration = 2.2 + best / (width * .18);
    _started = now;
    _step = blink ? BSBlinkOut : BSDrift;
    _view.roaming = YES;
    if (blink) {
        _view.blinkHeading = NSMakePoint((_to.x - _from.x) / best, (_from.y - _to.y) / best);
        [_view reactToBlink:NO];
    }
    if (play) play(blink ? @"blink" : [self nextDriftCue]);
}

- (void)tickAt:(NSTimeInterval)now window:(NSWindow *)window view:(BSPetView *)view
      permitted:(BOOL)permitted play:(void (^)(NSString *cue))play {
    _view = view;
    if (_last == 0) _wait = 8 + 9 * Fraction();
    CGFloat dt = _last ? fmin(.2, fmax(0, now - _last)) : 0;
    _last = now;
    NSRect frame = window.frame;
    NSPoint pointer = NSEvent.mouseLocation;
    CGFloat pad = NSWidth(frame) * .10;
    BOOL near = NSPointInRect(pointer, NSInsetRect(frame, -pad, -pad));
    if (_step == BSBlinkOut) {
        NSRect destination = NSMakeRect(_to.x, _to.y, NSWidth(frame), NSHeight(frame));
        near |= NSPointInRect(pointer, NSInsetRect(destination, -pad, -pad));
    }
    if (!permitted || near) {
        if (_step == BSBlinkOut) [view reactToBlink:YES];
        if (_step != BSRest) _wait = 8 + 9 * Fraction();
        _step = BSRest;
        view.roaming = NO;
        view.roamVelocity = NSZeroPoint;
        return;
    }
    NSTimeInterval age = now - _started;
    switch (_step) {
        case BSRest:
            if (!view.idleActActive && (_wait -= dt) <= 0) [self beginAt:now window:window play:play];
            break;
        case BSDrift: {
            CGFloat t = fmin(1, age / _duration), u = t * t * (3 - 2 * t);
            NSPoint a = Mix(_from, _bend, u), b = Mix(_bend, _to, u);
            [window setFrameOrigin:Mix(a, b, u)];
            CGFloat speed = 12 * t * (1 - t) / _duration;
            view.roamVelocity = NSMakePoint((b.x - a.x) * speed, (a.y - b.y) * speed);
            if (t >= 1) { _step = BSRest; view.roaming = NO; }
            break;
        }
        case BSBlinkOut:
            if (age >= .32) {
                [window setFrameOrigin:_to];
                [view reactToBlink:YES];
                _started = now;
                _step = BSBlinkIn;
            }
            break;
        case BSBlinkIn:
            if (age >= .32) { _step = BSRest; view.roaming = NO; }
            break;
    }
}
@end
