#import "PetController.h"
#import "FileOffering.h"
#import "PetView.h"
#import <math.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat PetSize = 360;
static const NSTimeInterval ChargeStep = 600;
static NSString *const ChargeKey = @"PetChargeTime";
static NSString *const LayoutKey = @"PetLegLayout";
static NSString *const VolumeKey = @"PetVolume";
static NSString *const MuteKey = @"PetMute";
static NSString *const RangeKey = @"PetWaveRange";

@interface BSWaveView : NSView
@property(nonatomic) NSPoint center;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat strength;
@property(nonatomic) CGFloat progress;
@end

@implementation BSWaveView
- (void)drawRect:(NSRect)dirtyRect
{
    NSRectFillUsingOperation(dirtyRect, NSCompositingOperationClear);
    NSInteger ringCount = self.strength >= 0.75 ? 3 : 1;
    for (NSInteger ring = 0; ring < ringCount; ring++) {
        CGFloat time = (self.progress - 0.12 * ring) / (1.0 - 0.12 * ring);
        if (time <= 0 || time >= 1) continue;
        CGFloat radius = 12 + self.radius * (1 - pow(1 - time, 1.45));
        NSRect oval = NSMakeRect(self.center.x - radius, self.center.y - radius, radius * 2, radius * 2);
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:oval];
        circle.lineWidth = 1 + 3 * self.strength * (1 - time);
        [[NSColor colorWithSRGBRed:0.44 green:0.76 blue:1
                            alpha:(1 - time) * (0.20 + 0.44 * self.strength)] setStroke];
        [circle stroke];
    }
}
@end

@interface BSPetController () <BSPetViewDelegate, NSMenuDelegate>
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) BSPetView *pet;
@property(nonatomic, strong) NSStatusItem *statusItem;
@property(nonatomic, strong) NSMenu *menu;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) BSFileOffering *offering;
@property(nonatomic, strong) NSDictionary<NSString *, NSSound *> *sounds;
@property(nonatomic, strong) NSMutableArray<NSPanel *> *wavePanels;
@property(nonatomic) NSTimeInterval waveStart;
@property(nonatomic) NSTimeInterval lastTick;
@property(nonatomic) NSTimeInterval lastSave;
@property(nonatomic) NSTimeInterval lastWallTime;
@property(nonatomic) NSTimeInterval waveDuration;
@property(nonatomic) NSTimeInterval grandUntil;
@property(nonatomic) NSTimeInterval insightRelease;
@property(nonatomic) BOOL insightWavePending;
@property(nonatomic) NSTimeInterval charge;
@property(nonatomic) NSTimeInterval insightEnd;
@property(nonatomic) NSUInteger resonanceSerial;
@property(nonatomic) NSPoint pressPoint;
@property(nonatomic) NSPoint pressOrigin;
@property(nonatomic) NSPoint target;
@property(nonatomic) NSPoint velocity;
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
    [defaults registerDefaults:@{LayoutKey:@1, VolumeKey:@70, MuteKey:@NO, RangeKey:@100}];
    self.charge = fmax(0, fmin(3 * ChargeStep, [defaults doubleForKey:ChargeKey]));
    self.offering = [BSFileOffering new];
    self.wavePanels = NSMutableArray.array;
    self.panel = [self transparentPanelWithFrame:NSMakeRect(0, 0, PetSize, PetSize)];
    self.pet = [[BSPetView alloc] initWithFrame:NSMakeRect(0, 0, PetSize, PetSize)];
    self.pet.petDelegate = self;
    self.pet.legLayout = [defaults integerForKey:LayoutKey] == 2 ? 2 : 1;
    self.pet.charge = self.charge / (3 * ChargeStep);
    self.panel.contentView = self.pet;
    self.panel.ignoresMouseEvents = YES;
    [self recall:nil];

    NSMutableDictionary *sounds = NSMutableDictionary.dictionary;
    for (NSString *name in @[@"ambient", @"resonance", @"grandstrike", @"grandcall", @"grandchoir", @"blink", @"constellation", @"absorb", @"appear"]) {
        NSString *path = [NSBundle.mainBundle pathForResource:name ofType:@"wav"];
        NSSound *sound = path ? [[NSSound alloc] initWithContentsOfFile:path byReference:YES] : nil;
        if (sound) sounds[name] = sound;
    }
    self.sounds = sounds;
    [self play:@"appear"];

    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.button.title = @"蓝星";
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

- (NSPoint)accessibleOrigin:(NSPoint)origin
{
    NSPoint center = NSMakePoint(origin.x + PetSize / 2, origin.y + PetSize / 2);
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
            nearest = NSMakePoint(candidate.x - PetSize / 2, candidate.y - PetSize / 2);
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
    [self.panel setFrameOrigin:[self accessibleOrigin:NSMakePoint(NSMidX(frame) - PetSize / 2,
                                                                   NSMidY(frame) - PetSize / 2)]];
    [self.panel orderFrontRegardless];
}

- (void)screensChanged:(NSNotification *)notification
{
    [self.panel setFrameOrigin:[self accessibleOrigin:self.panel.frame.origin]];
    [self closeWaves];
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
    if ((NSInteger)(self.charge / ChargeStep) > oldLevel) [self play:@"constellation"];

    if (self.insightEnd > 0 && wallTime >= self.insightEnd) {
        self.insightEnd = 0;
        self.pet.insightActive = NO;
        self.insightWavePending = YES;
    }
    if (self.insightWavePending && now >= self.grandUntil) {
        self.insightWavePending = NO;
        [self resonate:0.3];
    }
    self.lastTick = now;
    if (now - self.lastSave >= 10) {
        [self saveCharge];
        self.lastSave = now;
    }

    NSPoint cursor = NSEvent.mouseLocation;
    NSPoint origin = self.panel.frame.origin;
    CGFloat dt = fmin(elapsed, 0.05);
    if (self.dragging && self.pressed) {
        self.target = NSMakePoint(self.pressOrigin.x + cursor.x - self.pressPoint.x,
                                 self.pressOrigin.y + cursor.y - self.pressPoint.y);
        CGFloat travel = 1 - exp(-19 * dt);
        NSPoint next = NSMakePoint(origin.x + (self.target.x - origin.x) * travel,
                                  origin.y + (self.target.y - origin.y) * travel);
        if (dt > 0) {
            self.velocity = NSMakePoint((next.x - origin.x) / dt, (next.y - origin.y) / dt);
        }
        [self.panel setFrameOrigin:next];
    } else if (self.coasting) {
        NSPoint next = NSMakePoint(origin.x + self.velocity.x * dt, origin.y + self.velocity.y * dt);
        NSPoint bounded = [self accessibleOrigin:next];
        CGFloat decay = exp(-5.5 * dt);
        self.velocity = NSMakePoint(fabs(next.x - bounded.x) > 0.01 ? 0 : self.velocity.x * decay,
                                    fabs(next.y - bounded.y) > 0.01 ? 0 : self.velocity.y * decay);
        self.coasting = hypot(self.velocity.x, self.velocity.y) >= 9;
        if (!self.coasting) self.velocity = NSZeroPoint;
        [self.panel setFrameOrigin:bounded];
    }

    self.pet.velocity = NSMakePoint(self.velocity.x, -self.velocity.y);
    self.pet.needsDisplay = YES;

    if (!self.pressed) {
        NSPoint local = [self.pet convertPoint:[self.panel convertPointFromScreen:cursor] fromView:nil];
        BOOL ignore = [self.pet partAtPoint:local] == -2;
        if (self.panel.ignoresMouseEvents != ignore) self.panel.ignoresMouseEvents = ignore;
    }

    if (self.wavePanels.count) {
        CGFloat progress = (now - self.waveStart) / self.waveDuration;
        if (progress >= 1) [self closeWaves];
        for (NSPanel *panel in self.wavePanels) {
            BSWaveView *view = (BSWaveView *)panel.contentView;
            view.progress = progress;
            view.needsDisplay = YES;
        }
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
    self.velocity = NSZeroPoint;
}

- (void)petMouseDragged:(NSEvent *)event
{
    if (!self.pressed) return;
    NSPoint cursor = NSEvent.mouseLocation;
    self.dragging |= hypot(cursor.x - self.pressPoint.x, cursor.y - self.pressPoint.y) >= 5;
}

- (void)petMouseUp:(NSEvent *)event
{
    if (!self.pressed) return;
    self.pressed = NO;
    if (self.dragging) {
        self.dragging = NO;
        self.coasting = YES;
        CGFloat speed = hypot(self.velocity.x, self.velocity.y);
        if (speed > 2200) {
            self.velocity = NSMakePoint(self.velocity.x * 2200 / speed, self.velocity.y * 2200 / speed);
        }
        return;
    }

    NSInteger part = [self.pet partAtPoint:[self.pet convertPoint:event.locationInWindow fromView:nil]];
    if (part != self.pressedPart) return;
    if (part == -1 && CACurrentMediaTime() >= fmax(self.grandUntil, self.insightRelease)) {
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
    [self menuNeedsUpdate:self.menu];
    [NSMenu popUpContextMenu:self.menu withEvent:event forView:self.pet];
}

- (void)resonate:(CGFloat)strength
{
    [self.pet reactToCoreWithStrength:strength];
    NSUInteger serial = ++self.resonanceSerial;
    BOOL grand = strength >= 0.75;
    NSTimeInterval delay = grand ? 2.32 : (strength <= 0.34 ? 0.55 : 1.35);
    if (strength <= 0.34) self.insightRelease = CACurrentMediaTime() + delay;
    if (grand) {
        self.grandUntil = CACurrentMediaTime() + delay + 3.10;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.53 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self play:@"grandcall"];
        });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (serial != self.resonanceSerial) return;
        if (grand) {
            self.grandUntil = CACurrentMediaTime() + 3.10;
            [self play:@"grandstrike"];
            [self play:@"grandchoir"];
        } else {
            [self play:strength <= 0.34 ? @"ambient" : @"resonance"];
        }
        CGFloat range = [NSUserDefaults.standardUserDefaults integerForKey:RangeKey] / 100.0;
        if (range > 0) [self showWaveWithStrength:strength range:range];
    });
}

- (void)closeWaves
{
    for (NSPanel *panel in self.wavePanels) [panel orderOut:nil];
    [self.wavePanels removeAllObjects];
}

- (void)showWaveWithStrength:(CGFloat)strength range:(CGFloat)range
{
    [self closeWaves];
    NSPoint anchor = [self.pet convertPoint:self.pet.heartCenter toView:nil];
    NSPoint center = [self.panel convertPointToScreen:anchor];
    CGFloat radius = (210 + 420 * strength) * range;
    NSRect bounds = NSMakeRect(center.x - radius - 20, center.y - radius - 20,
                               2 * radius + 40, 2 * radius + 40);
    self.waveStart = CACurrentMediaTime();
    self.waveDuration = strength >= 0.75 ? 3.10 : 1.4;
    for (NSScreen *screen in NSScreen.screens) {
        NSRect frame = NSIntersectionRect(bounds, screen.frame);
        if (NSIsEmptyRect(frame)) continue;
        NSPanel *panel = [self transparentPanelWithFrame:frame];
        panel.ignoresMouseEvents = YES;
        panel.level = NSFloatingWindowLevel - 1;
        BSWaveView *wave = [[BSWaveView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
        wave.center = NSMakePoint(center.x - frame.origin.x, center.y - frame.origin.y);
        wave.radius = radius;
        wave.strength = strength;
        panel.contentView = wave;
        [self.wavePanels addObject:panel];
        [panel orderFrontRegardless];
    }
}

- (NSMenuItem *)append:(NSString *)title action:(SEL)action tag:(NSInteger)tag to:(NSMenu *)menu
{
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.tag = tag;
    return item;
}

- (NSMenu *)appendSubmenu:(NSString *)title to:(NSMenu *)menu
{
    NSMenuItem *item = [menu addItemWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:title];
    item.submenu = submenu;
    return submenu;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [menu removeAllItems];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMenu *instinct = [self appendSubmenu:@"本能" to:menu];
    NSMenu *layout = [self appendSubmenu:@"足肢布局" to:instinct];
    for (NSInteger option = 1; option <= 2; option++) {
        NSString *title = [NSString stringWithFormat:@"布局 %ld", (long)option];
        [self append:title action:@selector(changeLayout:) tag:option to:layout].state =
            self.pet.legLayout == option ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [self append:@"静音" action:@selector(toggleMute:) tag:0 to:instinct].state =
        [defaults boolForKey:MuteKey] ? NSControlStateValueOn : NSControlStateValueOff;
    NSMenu *volume = [self appendSubmenu:@"音量" to:instinct];
    for (NSNumber *value in @[@0, @25, @50, @70, @85, @100]) {
        NSString *title = [NSString stringWithFormat:@"%@%%", value];
        [self append:title action:@selector(changeVolume:) tag:value.integerValue to:volume].state =
            [defaults integerForKey:VolumeKey] == value.integerValue ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSMenu *range = [self appendSubmenu:@"新星之声范围" to:instinct];
    for (NSNumber *value in @[@0, @50, @100, @150, @200]) {
        NSString *title = [NSString stringWithFormat:@"%@%%", value];
        [self append:title action:@selector(changeRange:) tag:value.integerValue to:range].state =
            [defaults integerForKey:RangeKey] == value.integerValue ? NSControlStateValueOn : NSControlStateValueOff;
    }

    NSString *title = @"洞察";
    if (self.insightEnd > 0) {
        NSInteger remaining = ceil(fmax(0, self.insightEnd - NSDate.timeIntervalSinceReferenceDate));
        title = [NSString stringWithFormat:@"洞察（%ld:%02ld）", (long)(remaining / 60), (long)(remaining % 60)];
    }
    NSMenu *insight = [self appendSubmenu:title to:menu];
    for (NSNumber *minutes in @[@5, @15, @25]) {
        NSString *duration = [NSString stringWithFormat:@"%@ 分钟", minutes];
        [self append:duration action:@selector(startInsight:) tag:minutes.integerValue to:insight];
    }
    if (self.insightEnd > 0) [self append:@"取消洞察" action:@selector(cancelInsight:) tag:0 to:insight];

    if (self.offering.pendingCount) {
        NSString *restore = [NSString stringWithFormat:@"请求归还（%lu）", (unsigned long)self.offering.pendingCount];
        [self append:restore action:@selector(restoreOffering:) tag:0 to:menu];
    }
    [self append:@"找回蓝星" action:@selector(recall:) tag:0 to:menu];
    [menu addItem:NSMenuItem.separatorItem];
    [self append:@"退出蓝星" action:@selector(quit:) tag:0 to:menu];
}

- (void)changeLayout:(NSMenuItem *)item
{
    self.pet.legLayout = item.tag;
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:LayoutKey];
}

- (void)toggleMute:(id)sender
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL muted = ![defaults boolForKey:MuteKey];
    [defaults setBool:muted forKey:MuteKey];
    if (muted) for (NSSound *sound in self.sounds.allValues) [sound stop];
}

- (void)changeVolume:(NSMenuItem *)item
{
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:VolumeKey];
    for (NSSound *sound in self.sounds.allValues) sound.volume = item.tag / 100.0;
    [self play:@"blink"];
}

- (void)changeRange:(NSMenuItem *)item
{
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:RangeKey];
    if (item.tag == 0) [self closeWaves];
}

- (void)startInsight:(NSMenuItem *)item
{
    [self tick:nil];
    self.insightEnd = NSDate.timeIntervalSinceReferenceDate + item.tag * 60.0;
    self.pet.insightActive = YES;
}

- (void)cancelInsight:(id)sender
{
    [self tick:nil];
    self.insightEnd = 0;
    self.pet.insightActive = NO;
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
    if (self.completingDrop) return NO;
    self.completingDrop = YES;
    self.coasting = NO;
    self.velocity = NSZeroPoint;
    NSMutableArray<NSString *> *errors = NSMutableArray.array;
    NSUInteger count = [self.offering trashURLs:urls errors:errors];
    self.completingDrop = NO;
    if (count) {
        self.charge = fmin(3 * ChargeStep, self.charge + 60.0 * count);
        self.pet.charge = self.charge / (3 * ChargeStep);
        [self saveCharge];
        if (CACurrentMediaTime() >= fmax(self.grandUntil, self.insightRelease)) {
            [self.pet reactToCoreWithStrength:0.3];
        }
        [self play:@"absorb"];
    }
    [self showFileErrors:errors title:@"部分文件无法移到废纸篓"];
    return count > 0;
}

- (void)restoreOffering:(id)sender
{
    NSMutableArray<NSString *> *errors = NSMutableArray.array;
    [self.offering restoreWithErrors:errors];
    [self showFileErrors:errors title:@"部分文件无法归还"];
}

- (void)quit:(id)sender
{
    [NSApp terminate:sender];
}
@end
