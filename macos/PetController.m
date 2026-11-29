#import "PetController.h"
#import "FileOffering.h"
#import "PetView.h"
#import "OrbitShelf.h"
#import "ReferenceTether.h"
#import "WorkPanel.h"
#import "LoginItem.h"
#import "ResonanceEffects.h"
#import "Roaming.h"
#import <math.h>
#include <dlfcn.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat PetSize = 360;
static const NSTimeInterval ChargeStep = 600;
static NSString *const ChargeKey = @"PetChargeTime";
static NSString *const LayoutKey = @"PetLegLayout";
static NSString *const VolumeKey = @"PetVolume";
static NSString *const MuteKey = @"PetMute";
static NSString *const RangeKey = @"PetWaveRange";
static NSString *const SizeKey = @"PetSizePercent";
static NSString *const TopKey = @"PetAlwaysOnTop";
static NSString *const RoamKey = @"PetRoaming";
static NSString *const ThemeKey = @"PetStarryCore";
static NSString *const RefractionKey = @"PetDesktopRefraction";

@interface BSPetController () <BSPetViewDelegate, NSMenuDelegate>
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) BSPetView *pet;
@property(nonatomic, strong) NSStatusItem *statusItem;
@property(nonatomic, strong) NSMenu *menu;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) BSFileOffering *offering;
@property(nonatomic, strong) BSReferenceTether *references;
@property(nonatomic, strong) BSWorkPanel *commands;
@property(nonatomic, strong) BSResonanceEffects *effects;
@property(nonatomic, strong) BSRoaming *roam;
@property(nonatomic) BOOL fileHover, fileDragTracking, exiting;
@property(nonatomic) NSInteger dragPasteboardVersion;
@property(nonatomic) BOOL dragButtonWasDown;
@property(nonatomic, copy) NSString *loginError;
@property(nonatomic, strong) NSPanel *caption;
@property(nonatomic, strong) NSDictionary<NSString *, NSSound *> *sounds;
@property(nonatomic) NSTimeInterval lastTick;
@property(nonatomic) NSTimeInterval lastSave;
@property(nonatomic) NSTimeInterval lastWallTime;
@property(nonatomic) NSTimeInterval grandUntil;
@property(nonatomic) NSTimeInterval insightRelease;
@property(nonatomic) BOOL insightWavePending;
@property(nonatomic) BOOL trashWavePending;
@property(nonatomic) NSTimeInterval charge;
@property(nonatomic) NSTimeInterval insightEnd;
@property(nonatomic) NSUInteger resonanceSerial;
@property(nonatomic) NSPoint pressPoint;
@property(nonatomic) NSPoint pressOrigin;
@property(nonatomic) NSPoint target;
@property(nonatomic) NSPoint sampledDragTarget;
@property(nonatomic) NSPoint velocity;
@property(nonatomic) NSTimeInterval motionStamp, heldTargetTime;
@property(nonatomic) NSInteger pressedPart;
@property(nonatomic) BOOL pressed;
@property(nonatomic) BOOL dragging;
@property(nonatomic) BOOL coasting;
@property(nonatomic) BOOL completingDrop;
@end

@implementation BSPetController

- (NSPanel *)transparentPanelWithFrame:(NSRect)frame
{
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                                backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.hidesOnDeactivate = NO;
    panel.releasedWhenClosed = NO;
    panel.level = NSFloatingWindowLevel;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary |
                               NSWindowCollectionBehaviorIgnoresCycle;
    return panel;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults registerDefaults:@{LayoutKey:@1, VolumeKey:@70, MuteKey:@NO, RangeKey:@100, SizeKey:@100, TopKey:@YES}];
    self.charge = fmax(0, fmin(3 * ChargeStep, [defaults doubleForKey:ChargeKey]));
    self.offering = [BSFileOffering new];
    self.panel = [self transparentPanelWithFrame:NSMakeRect(0, 0, PetSize, PetSize)];
    self.pet = [[BSPetView alloc] initWithFrame:NSMakeRect(0, 0, PetSize, PetSize)];
    self.pet.petDelegate = self;
    self.pet.legLayout = [defaults integerForKey:LayoutKey] == 2 ? 2 : 1;
    self.pet.charge = self.charge / (3 * ChargeStep);
    self.panel.contentView = self.pet;
    self.pet.starryCore = [defaults boolForKey:ThemeKey];
    self.pet.level = (NSInteger)(self.charge / ChargeStep);
    self.effects = [BSResonanceEffects new];
    self.effects.desktopRefractionEnabled = [defaults boolForKey:RefractionKey];
    self.roam = [BSRoaming new];
    [self setSizePercent:[defaults integerForKey:SizeKey]];
    [self setupInteractions];
    __weak BSPetController *weak = self;
    [self.offering startObservingTrashWithHandler:^{ weak.trashWavePending = YES; }];
    self.panel.level = [defaults boolForKey:TopKey] ? NSFloatingWindowLevel : NSNormalWindowLevel;
    self.panel.ignoresMouseEvents = YES;
    self.dragPasteboardVersion = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag].changeCount;
    [self recall:nil];

    NSMutableDictionary *sounds = NSMutableDictionary.dictionary;
    for (NSString *name in @[@"ambient", @"resonance", @"grandstrike", @"grandcall", @"grandchoir", @"blink", @"constellation", @"absorb", @"appear", @"disappear", @"charge", @"attract", @"roam", @"roamecho", @"roamundertow", @"roamveil", @"chime"]) {
        NSString *path = [NSBundle.mainBundle pathForResource:name ofType:@"wav"];
        NSSound *sound = path ? [[NSSound alloc] initWithContentsOfFile:path byReference:YES] : nil;
        if (sound) sounds[name] = sound;
    }
    self.sounds = sounds;
    [self.pet reactToAppearance:YES];
    [self play:@"appear"];

    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.button.title = @"碧蓝新星";
    self.menu = [[NSMenu alloc] initWithTitle:@"蓝星"];
    self.menu.delegate = self;
    [self menuNeedsUpdate:self.menu];
    self.statusItem.menu = self.menu;

    self.lastSave = self.lastTick = CACurrentMediaTime();
    self.lastWallTime = NSDate.timeIntervalSinceReferenceDate;
    self.timer = [NSTimer timerWithTimeInterval:1.0 / 60.0 target:self selector:@selector(tick:)
                                       userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screensChanged:)
                                               name:NSApplicationDidChangeScreenParametersNotification object:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    [self.commands close];
    [self.offering stopObservingTrash];
    [self.references detachAll];
    [self.effects close];
    [self saveCharge];
    [self.timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)play:(NSString *)cue
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults boolForKey:MuteKey]) return;
    NSSound *sound = self.sounds[cue];
    [sound stop];
    sound.volume = [defaults integerForKey:VolumeKey] / 100.0;
    [sound play];
}

- (void)saveCharge
{
    [NSUserDefaults.standardUserDefaults setDouble:self.charge forKey:ChargeKey];
}

- (NSPoint)screenHeart
{
    return [self.panel convertPointToScreen:[self.pet convertPoint:self.pet.heartCenter toView:nil]];
}

- (void)setSizePercent:(NSInteger)percent
{
    CGFloat side = PetSize * MIN(175, MAX(50, percent)) / 100.;
    NSRect old = self.panel.frame;
    [self.panel setFrame:NSMakeRect(NSMidX(old)-side/2, NSMidY(old)-side/2, side, side) display:YES];
}

- (void)setupInteractions
{
    __weak BSPetController *weak = self;
    BSOrbitShelf *shelf = [BSOrbitShelf new];
    self.pet.orbitShelf = shelf;
    shelf.absorb = ^BOOL(NSArray<NSURL *> *urls, NSSet<NSURL *> **successful) {
        BOOL taken = [weak petOfferFiles:urls];
        if (successful) *successful = taken ? weak.offering.lastTrashedURLs : NSSet.set;
        return taken;
    };
    shelf.openAndPin = ^BOOL(NSURL *url) { return [weak.references openAndPinURL:url nearFoot:-1]; };
    shelf.pinAtFoot = ^BOOL(NSURL *url, NSInteger foot) {
        return [weak petCanPinURL:url nearFoot:foot] && [weak petPinURL:url nearFoot:foot];
    };
    self.references = [[BSReferenceTether alloc] initWithPetWindow:self.panel footPoints:^NSArray<NSValue *> *{
        BSPetView *view = weak.pet;
        NSMutableArray *points = [NSMutableArray arrayWithCapacity:52];
        NSValue *missing = [NSValue valueWithPoint:NSMakePoint(NAN, NAN)];
        for (NSUInteger i=0; i<52; i++) [points addObject:missing];
        for (NSNumber *number in view.activeFeet) {
            NSPoint toe = [view convertPoint:[view footTip:number.integerValue] toView:nil];
            points[number.unsignedIntegerValue] = [NSValue valueWithPoint:[view.window convertPointToScreen:toe]];
        }
        return points;
    } gripChanged:^(NSUInteger foot, CGFloat progress, BOOL attached, NSPoint contact) {
        BSPetView *view = weak.pet;
        if (!attached && progress <= 0) {
            [view setGripForFoot:foot progress:0 attached:NO];
            return;
        }
        NSPoint target = [view convertPoint:[view.window convertPointFromScreen:contact] fromView:nil];
        [view setGripForFoot:foot target:target progress:progress attached:attached];
    } fileDetached:^(NSURL *url, BOOL restoreStar) {
        if (restoreStar && url) [weak.pet.orbitShelf addURLs:@[url] direction:1];
    }];
    self.references.previewFailed = ^(NSURL *url, NSString *message) { [weak subtitle:message]; };
    self.commands = [[BSWorkPanel alloc] initWithReadState:^NSDictionary *{ return [weak commandState]; }
        action:^(NSString *name, id value) { [weak performCommand:name value:value]; }];
}

- (BOOL)petCanPinURL:(NSURL *)url nearFoot:(NSInteger)foot
{
    return !self.pet.pressured && [self.references canPinURL:url nearFoot:foot];
}

- (BOOL)petPinURL:(NSURL *)url nearFoot:(NSInteger)foot
{
    return [self.references openAndPinURL:url nearFoot:foot];
}

- (void)petFileHoverChanged:(BOOL)active
{
    if (active == self.fileHover) return;
    self.fileHover = active;
    if (active && !self.pet.pressured) [self play:@"attract"];
    else [self.sounds[@"attract"] stop];
}

- (NSPoint)accessibleOrigin:(NSPoint)origin
{
    CGFloat half = self.panel.frame.size.width * .5;
    NSPoint center = NSMakePoint(origin.x + half, origin.y + half);
    NSPoint nearest = origin;
    CGFloat distance = CGFLOAT_MAX;
    for (NSScreen *screen in NSScreen.screens) {
        NSRect frame = screen.frame;
        if (NSPointInRect(center, frame)) return origin;
        frame = NSInsetRect(frame, 1, 1);
        NSPoint candidate = NSMakePoint(fmax(NSMinX(frame), fmin(NSMaxX(frame), center.x)),
                                        fmax(NSMinY(frame), fmin(NSMaxY(frame), center.y)));
        CGFloat candidateDistance = hypot(candidate.x - center.x, candidate.y - center.y);
        if (candidateDistance < distance) {
            distance = candidateDistance;
            nearest = NSMakePoint(candidate.x - half, candidate.y - half);
        }
    }
    return nearest;
}

- (void)recall:(id)sender
{
    NSPoint cursor = NSEvent.mouseLocation;
    NSScreen *destination = NSScreen.mainScreen;
    for (NSScreen *screen in NSScreen.screens) {
        if (NSPointInRect(cursor, screen.frame)) {
            destination = screen;
            break;
        }
    }
    const NSRect frame = destination.visibleFrame;
    self.pressed = self.dragging = self.coasting = NO;
    self.velocity = NSZeroPoint;
    CGFloat half = self.panel.frame.size.width * .5;
    [self.panel setFrameOrigin:[self accessibleOrigin:NSMakePoint(NSMidX(frame) - half, NSMidY(frame) - half)]];
    [self.roam reset];
    [self.panel orderFrontRegardless];
}

- (void)screensChanged:(NSNotification *)notification
{
    [self.panel setFrameOrigin:[self accessibleOrigin:self.panel.frame.origin]];
    [self.effects close];
}

- (void)sampleDragAt:(NSPoint)cursor
{
    if (!self.pressed) return;
    CGFloat dx = cursor.x - self.pressPoint.x, dy = cursor.y - self.pressPoint.y;
    if (!self.dragging) {
        if (dx * dx + dy * dy < 25) return;
        [self.roam reset];
        self.dragging = YES;
    }
    self.target = NSMakePoint(self.pressOrigin.x + dx, self.pressOrigin.y + dy);
}

- (void)advanceMotionAt:(NSTimeInterval)now
{
    NSTimeInterval dt = self.motionStamp > 0 ? fmin(.13, now - self.motionStamp) : 0;
    self.motionStamp = now;
    if (dt <= 0 || (!self.dragging && !self.coasting)) return;
    NSRect frame = self.panel.frame;
    NSPoint position = frame.origin, velocity = self.velocity;
    NSPoint target = self.target;
    BOOL still = NSEqualPoints(target, self.sampledDragTarget);
    self.sampledDragTarget = target;
    NSTimeInterval held = self.heldTargetTime;
    for (NSTimeInterval left = dt; left > .00001;) {
        NSTimeInterval h = fmin(left, 1.0 / 120.0);
        left -= h;
        if (self.dragging) {
            held = still ? held + h : 0;
            CGFloat settle = fmax(0, fmin(1, (held - .06) / .12));
            CGFloat spring = 36 + 28 * settle, damping = 7 * settle;
            CGFloat ax = (target.x - position.x) * spring - velocity.x * (5 + damping);
            CGFloat ay = (target.y - position.y) * spring - velocity.y * (5 + damping);
            CGFloat force = hypot(ax, ay);
            CGFloat limit = 2800;
            if (settle > 0 && ax * velocity.x + ay * velocity.y < 0) limit += hypot(velocity.x, velocity.y) * damping;
            if (force > limit) { ax *= limit / force; ay *= limit / force; }
            velocity.x += ax * h;
            velocity.y += ay * h;
        } else {
            CGFloat decay = exp(-2.75 * h);
            velocity.x *= decay;
            velocity.y *= decay;
        }
        position.x += velocity.x * h;
        position.y += velocity.y * h;
    }
    self.heldTargetTime = held;
    if (self.coasting) {
        NSScreen *screen = self.panel.screen ?: NSScreen.mainScreen;
        if (screen) {
            NSRect area = screen.visibleFrame;
            CGFloat x = fmax(NSMinX(area), fmin(NSMaxX(area) - NSWidth(frame), position.x));
            CGFloat y = fmax(NSMinY(area), fmin(NSMaxY(area) - NSHeight(frame), position.y));
            if (position.x != x) velocity.x = 0;
            if (position.y != y) velocity.y = 0;
            position = NSMakePoint(x, y);
        }
        if (hypot(velocity.x, velocity.y) < 2) {
            self.coasting = NO;
            velocity = NSZeroPoint;
        }
    }
    self.velocity = velocity;
    [self.panel setFrameOrigin:position];
}

- (void)tick:(NSTimer *)timer
{
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval elapsed = now - self.lastTick;
    NSTimeInterval wallTime = NSDate.timeIntervalSinceReferenceDate;
    NSTimeInterval focus = self.insightEnd > 0
        ? fmin(elapsed, fmax(0, fmin(wallTime, self.insightEnd) - self.lastWallTime)) : 0;
    self.lastWallTime = wallTime;
    NSInteger oldLevel = self.charge / ChargeStep;
    self.charge = fmin(3 * ChargeStep, self.charge + elapsed + focus);
    self.pet.charge = self.charge / (3 * ChargeStep);
    self.pet.level = (NSInteger)(self.charge / ChargeStep);
    if ((NSInteger)(self.charge / ChargeStep) > oldLevel) [self play:@"constellation"];

    if (self.insightEnd > 0 && wallTime >= self.insightEnd) {
        self.insightEnd = 0;
        self.pet.insightActive = NO;
        self.insightWavePending = YES;
    }
    if (self.insightWavePending && now >= fmax(self.grandUntil, self.insightRelease)) {
        self.insightWavePending = NO;
        [self resonate:0.3];
    }
    if (self.trashWavePending && !self.exiting && now >= fmax(self.grandUntil, self.insightRelease)) {
        self.trashWavePending = NO;
        BOOL grand = self.charge >= 3 * ChargeStep;
        if (grand) { self.charge = 0; self.pet.charge = 0; [self saveCharge]; }
        [self resonate:grand ? 1.0 : .5];
    }
    self.lastTick = now;
    if (now - self.lastSave >= 10) {
        [self saveCharge];
        self.lastSave = now;
    }

    NSPoint cursor = NSEvent.mouseLocation;
    if (NSEvent.pressedMouseButtons & 1) [self sampleDragAt:cursor];
    [self advanceMotionAt:now];

    self.pet.velocity = NSMakePoint(self.velocity.x, -self.velocity.y);
    self.pet.dragging = self.dragging || self.coasting;
    self.pet.fixedInPlace = self.references.count > 0 || self.exiting;
    BOOL roamAllowed = !self.pet.fixedInPlace && !self.pressed && !self.coasting && !self.fileHover &&
        !self.pet.insightActive && !self.pet.pressured && now >= fmax(self.grandUntil, self.insightRelease) &&
        [NSUserDefaults.standardUserDefaults boolForKey:RoamKey];
    [self.roam tickAt:now window:self.panel view:self.pet permitted:roamAllowed play:^(NSString *cue) { [self play:cue]; }];
    [self.references tickWithPetDragging:self.dragging || self.coasting];
    NSInteger windowLevel = self.references.count ? NSFloatingWindowLevel + 1 :
        ([NSUserDefaults.standardUserDefaults boolForKey:TopKey] ? NSFloatingWindowLevel : NSNormalWindowLevel);
    if (self.panel.level != windowLevel) self.panel.level = windowLevel;
    NSPoint local = [self.pet convertPoint:[self.panel convertPointFromScreen:cursor] fromView:nil];
    self.pet.attentionPoint = local;
    self.pet.needsDisplay = YES;

    BOOL leftDown = (NSEvent.pressedMouseButtons & 1) != 0;
    if (!leftDown && self.dragButtonWasDown) {
        self.fileDragTracking = NO;
        self.dragPasteboardVersion = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag].changeCount;
    }
    self.dragButtonWasDown = leftDown;
    if (!self.pressed) {
        BOOL fileDrag = NO;
        if (leftDown && NSPointInRect(local, self.pet.bounds)) {
            NSPasteboard *board = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
            NSInteger version = board.changeCount;
            if (self.dragPasteboardVersion != version) {
                self.dragPasteboardVersion = version;
                self.fileDragTracking = [board.types containsObject:NSPasteboardTypeFileURL];
            }
            fileDrag = self.fileDragTracking;
        }
        self.pet.fileDragTracking = fileDrag;
        BOOL ignore = !fileDrag && ![self.pet interactiveAtPoint:local];
        if (self.panel.ignoresMouseEvents != ignore) self.panel.ignoresMouseEvents = ignore;
    }
}

- (void)petMouseDown:(NSEvent *)event
{
    NSPoint location = [self.pet convertPoint:event.locationInWindow fromView:nil];
    self.pressedPart = [self.pet partAtPoint:location];
    if (self.pressedPart == -2) return;
    self.pressed = YES;
    self.dragging = self.coasting = NO;
    self.pressPoint = [self.panel convertPointToScreen:event.locationInWindow];
    self.pressOrigin = self.panel.frame.origin;
    self.target = self.sampledDragTarget = self.pressOrigin;
    self.heldTargetTime = 0;
    self.motionStamp = CACurrentMediaTime();
    self.velocity = NSZeroPoint;
}

- (void)petMouseDragged:(NSEvent *)event
{
    [self sampleDragAt:[self.panel convertPointToScreen:event.locationInWindow]];
}

- (void)petMouseUp:(NSEvent *)event
{
    if (!self.pressed) return;
    [self sampleDragAt:[self.panel convertPointToScreen:event.locationInWindow]];
    self.pressed = NO;
    if (self.dragging) {
        self.dragging = NO;
        self.coasting = YES;
        NSRect frame = self.panel.frame;
        NSPoint pull = NSMakePoint(self.target.x - NSMinX(frame), self.target.y - NSMinY(frame));
        CGFloat carry = fmin(85, hypot(pull.x, pull.y) * 1.8);
        CGFloat speed = hypot(self.velocity.x, self.velocity.y);
        if (speed < carry) {
            NSPoint direction = speed > 8 ? self.velocity : pull;
            CGFloat length = hypot(direction.x, direction.y);
            self.velocity = NSMakePoint(direction.x * carry / length, direction.y * carry / length);
            speed = carry;
        }
        CGFloat limit = NSWidth(frame) * 2.8;
        if (speed > limit) {
            self.velocity = NSMakePoint(self.velocity.x * limit / speed, self.velocity.y * limit / speed);
        }
        return;
    }

    NSInteger part = [self.pet partAtPoint:[self.pet convertPoint:event.locationInWindow fromView:nil]];
    if (part != self.pressedPart) return;
    if (part == -1 && CACurrentMediaTime() >= fmax(self.grandUntil, self.insightRelease)) {
        if (self.pet.orbitShelf.isSealed) {
            [self setSealed:NO];
            return;
        }
        BOOL grand = self.charge >= 3 * ChargeStep;
        if (grand) {
            self.charge = 0;
            self.pet.charge = 0;
            [self saveCharge];
        }
        [self resonate:grand ? 1.0 : 0.5];
    } else if (part >= 0) {
        [self.pet reactToLeg:part];
        [self play:@"blink"];
    }
}

- (void)petRightMouseDown:(NSEvent *)event
{
    self.coasting = NO;
    self.velocity = NSZeroPoint;
    [self.commands showAtScreenPoint:[self.panel convertPointToScreen:event.locationInWindow]];
}

- (void)resonate:(CGFloat)strength
{
    [self.pet reactToCoreWithStrength:strength];
    NSUInteger serial = ++self.resonanceSerial;
    BOOL grand = strength >= 0.75;
    NSTimeInterval delay = grand ? 2.32 : (strength <= 0.34 ? 0.55 : 1.35);
    if (!grand) self.insightRelease = CACurrentMediaTime() + delay;
    if (grand) {
        [self.pet reactToGrandWave];
        self.grandUntil = CACurrentMediaTime() + delay + 3.10;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.53 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (serial != self.resonanceSerial || self.exiting) return;
            [self.effects windupAt:self.screenHeart];
            [self play:@"grandcall"];
        });
    }
    if (strength > 0.34) [self play:@"charge"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (serial != self.resonanceSerial || self.exiting) return;
        if (grand) {
            self.grandUntil = CACurrentMediaTime() + 3.10;
            [self play:@"grandstrike"];
            [self play:@"grandchoir"];
        } else {
            [self play:strength <= 0.34 ? @"ambient" : @"resonance"];
        }
        CGFloat range = [NSUserDefaults.standardUserDefaults integerForKey:RangeKey] / 100.0;
        if (range > 0) [self.effects emitAt:self.screenHeart strength:strength range:range];
    });
}

- (NSMenuItem *)append:(NSString *)title action:(SEL)action tag:(NSInteger)tag to:(NSMenu *)menu
{
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.tag = tag;
    return item;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [menu removeAllItems];
    [self append:@"工作指令" action:@selector(openWork:) tag:0 to:menu];
    [self append:@"找回碧蓝新星" action:@selector(recall:) tag:0 to:menu];
    [menu addItem:NSMenuItem.separatorItem];
    [self append:@"退出" action:@selector(quit:) tag:0 to:menu];
}

- (void)openWork:(id)sender { [self.commands showAtScreenPoint:NSEvent.mouseLocation]; }

- (NSDictionary *)commandState
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    return @{@"volume":@([d integerForKey:VolumeKey]), @"wave":@([d integerForKey:RangeKey]),
             @"size":@([d integerForKey:SizeKey]), @"muted":@([d boolForKey:MuteKey]),
             @"pinned":@([d boolForKey:TopKey]), @"roaming":@([d boolForKey:RoamKey]),
             @"login":@(BSLoginItem.isEnabled), @"loginError":self.loginError ?: @"",
             @"legLayout":@(self.pet.legLayout == 2), @"theme":@(self.pet.starryCore),
             @"refraction":@(self.effects.desktopRefractionEnabled),
             @"insightRemaining":@(ceil(MAX(0, self.insightEnd - NSDate.timeIntervalSinceReferenceDate))),
             @"pendingCount":@(self.offering.pendingCount)};
}

- (void)setSealed:(BOOL)sealed
{
    self.pet.pressured = sealed;
    self.pet.orbitShelf.sealed = sealed;
    [self.roam reset];
    if (sealed) [self petFileHoverChanged:NO];
}

- (void)subtitle:(NSString *)message
{
    [self.caption orderOut:nil];
    NSTextField *label = [NSTextField labelWithString:message];
    label.alignment = NSTextAlignmentCenter;
    label.textColor = NSColor.whiteColor;
    label.font = [NSFont systemFontOfSize:13];
    NSPoint heart = self.screenHeart;
    CGFloat width = MAX(100, label.intrinsicContentSize.width + 28);
    NSRect frame = NSMakeRect(heart.x - width/2, heart.y - self.panel.frame.size.height * .44, width, 32);
    NSPanel *caption = [self transparentPanelWithFrame:frame];
    caption.ignoresMouseEvents = YES;
    caption.level = self.panel.level + 1;
    NSView *back = caption.contentView;
    back.wantsLayer = YES;
    back.layer.cornerRadius = 10;
    back.layer.backgroundColor = [NSColor colorWithSRGBRed:.04 green:.09 blue:.14 alpha:.9].CGColor;
    label.frame = NSMakeRect(4, 7, width-8, 18);
    [back addSubview:label];
    self.caption = caption;
    [caption orderFrontRegardless];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [caption orderOut:nil];
        if (self.caption == caption) self.caption = nil;
    });
}

- (void)performCommand:(NSString *)action value:(id)value
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([action isEqual:@"volume"] || [action isEqual:@"muted"]) {
        if ([action isEqual:@"volume"]) [d setInteger:MAX(0, MIN(100, [value integerValue])) forKey:VolumeKey];
        else [d setBool:[value boolValue] forKey:MuteKey];
        for (NSSound *sound in self.sounds.allValues)
            sound.volume = [d boolForKey:MuteKey] ? 0 : [d integerForKey:VolumeKey] / 100.;
    } else if ([action isEqual:@"wave"]) {
        [d setInteger:MAX(0, MIN(200, [value integerValue])) forKey:RangeKey];
        if (![value integerValue]) [self.effects close];
    } else if ([action isEqual:@"size"]) {
        [d setInteger:[value integerValue] forKey:SizeKey];
        [self setSizePercent:[value integerValue]];
    } else if ([action isEqual:@"legLayout"]) {
        NSInteger layout = [value integerValue] == 1 ? 2 : 1;
        if (self.pet.legLayout != layout) [self.references detachAll];
        self.pet.legLayout = layout;
        [d setInteger:layout forKey:LayoutKey];
    } else if ([action isEqual:@"theme"]) {
        self.pet.starryCore = [value boolValue];
        [d setBool:self.pet.starryCore forKey:ThemeKey];
    } else if ([action isEqual:@"pinned"] || [action isEqual:@"roaming"]) {
        [d setBool:[value boolValue] forKey:[action isEqual:@"pinned"] ? TopKey : RoamKey];
        [self.roam reset];
    } else if ([action isEqual:@"login"]) {
        NSError *error = nil;
        self.loginError = [BSLoginItem setEnabled:[value boolValue] error:&error] ? nil : error.localizedDescription;
    } else if ([action isEqual:@"refraction"]) {
        self.effects.desktopRefractionEnabled = [value boolValue];
        [d setBool:self.effects.desktopRefractionEnabled forKey:RefractionKey];
        if (self.effects.desktopRefractionEnabled) {
            bool (*request)(void) = (bool (*)(void))dlsym(RTLD_DEFAULT, "CGRequestScreenCaptureAccess");
            if (!request || !request()) [self subtitle:@"已启用光晕；桌面折射需要屏幕录制权限"];
        }
    } else if ([action isEqual:@"insightStart"] || [action isEqual:@"insightCancel"]) {
        [self tick:nil];
        NSInteger seconds = [action isEqual:@"insightStart"] ? MAX(1, MIN(59999, [value integerValue])) : 0;
        self.insightEnd = seconds ? NSDate.timeIntervalSinceReferenceDate + seconds : 0;
        self.pet.insightActive = seconds > 0;
        [self.roam reset];
    } else if ([action isEqual:@"strike"]) {
        [self setSealed:!self.pet.pressured];
    } else if ([action isEqual:@"restoreFiles"]) {
        if (self.completingDrop) { [self subtitle:@"吸收处理中"]; return; }
        [self restoreOffering:nil];
    } else if ([action isEqual:@"embrace"]) {
        if (self.completingDrop) { [self subtitle:@"吸收处理中"]; return; }
        [self.offering emptySystemTrashWithCompletion:^(BOOL emptied, NSString *message) {
            if (emptied) self.trashWavePending = YES;
            else if (message.length) [self subtitle:message];
            else [self subtitle:@"沉默不语"];
        }];
    } else if ([action isEqual:@"requestAccessibility"]) [self.references requestWindowAccess];
    else if ([action isEqual:@"raiseReferences"]) [self.references raiseReferences];
    else if ([action isEqual:@"previewReference"]) {
        NSOpenPanel *picker = [NSOpenPanel openPanel];
        picker.allowsMultipleSelection = NO;
        [picker beginWithCompletionHandler:^(NSModalResponse result) {
            if (result == NSModalResponseOK && ![self.references openPreviewAndPinURL:picker.URL nearFoot:-1])
                [self subtitle:@"当前无法钉住这个文件"];
        }];
    } else if ([action isEqual:@"openTrash"]) [self.offering openTrash];
    else if ([action isEqual:@"findPet"]) [self recall:nil];
    else if ([action isEqual:@"quit"]) [self quit:nil];
}

- (void)showFileErrors:(NSArray<NSString *> *)errors title:(NSString *)title
{
    if (!errors.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSAlert *alert = [NSAlert new];
        alert.messageText = title;
        NSUInteger count = MIN(errors.count, 8);
        alert.informativeText = [[errors subarrayWithRange:NSMakeRange(0, count)] componentsJoinedByString:@"\n"];
        if (errors.count > count) {
            alert.informativeText = [alert.informativeText stringByAppendingFormat:@"\n以及其他 %lu 项", (unsigned long)(errors.count - count)];
        }
        [alert addButtonWithTitle:@"好"];
        [NSApp activateIgnoringOtherApps:YES];
        [alert runModal];
    });
}

- (BOOL)petOfferFiles:(NSArray<NSURL *> *)urls
{
    if (self.completingDrop) { [self subtitle:@"吸收处理中"]; return NO; }
    self.completingDrop = YES;
    self.coasting = NO;
    self.velocity = NSZeroPoint;
    NSMutableArray<NSString *> *errors = NSMutableArray.array;
    NSUInteger count = [self.offering trashURLs:urls errors:errors];
    if (count) {
        [self play:@"absorb"];
        [self.offering measureLastOfferingWithCompletion:^(unsigned long long bytes, NSUInteger files) {
            self.completingDrop = NO;
            NSInteger before = (NSInteger)(self.charge / ChargeStep);
            self.charge = fmin(3 * ChargeStep, self.charge + 60.0 * files);
            self.pet.charge = self.charge / (3 * ChargeStep);
            self.pet.level = (NSInteger)(self.charge / ChargeStep);
            if (self.pet.level > before) [self play:@"constellation"];
            [self saveCharge];
            if (CACurrentMediaTime() >= fmax(self.grandUntil, self.insightRelease)) {
                NSInteger tier = bytes < 100ULL*1024*1024 ? 1 : bytes < 500ULL*1024*1024 ? 2 : bytes < 1024ULL*1024*1024 ? 3 : 4;
                [self.pet reactToAbsorption:tier];
                [self.effects mealAt:self.screenHeart tier:tier];
            }
        }];
    } else self.completingDrop = NO;
    [self showFileErrors:errors title:@"部分文件无法移到废纸篓"];
    return count > 0;
}

- (void)restoreOffering:(id)sender
{
    NSMutableArray<NSString *> *errors = NSMutableArray.array;
    NSArray *restored = [self.offering restoreWithErrors:errors];
    if (restored.count) {
        [self.pet.orbitShelf addURLs:restored direction:1];
        [self.pet reactToEjection];
        [self play:@"chime"];
    } else [self subtitle:@"沉默不语"];
    if (errors.count && restored.count) [self showFileErrors:errors title:@"部分文件仍在废纸篓"];
}

- (void)quit:(id)sender
{
    if (self.exiting) return;
    self.exiting = YES;
    [self.commands close];
    [self.references detachAll];
    [self.effects close];
    [self.pet reactToAppearance:NO];
    [self play:@"disappear"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.16 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}
@end
