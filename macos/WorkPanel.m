#import "WorkPanel.h"
#import <QuartzCore/QuartzCore.h>

@interface BSWorkPanel ()
@property(nonatomic, copy) NSDictionary *(^read)(void);
@property(nonatomic, copy) void (^action)(NSString *, id);
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) NSView *body;
@property(nonatomic, strong) NSTextField *minutes;
@property(nonatomic, strong) NSTextField *seconds;
@property(nonatomic, strong) NSTextField *status;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *sliderLabels;
@property(nonatomic) NSInteger page;
@property(nonatomic) NSPoint anchor;
@property(nonatomic) BOOL displayingFocus;
@property(nonatomic) int enteredMinutes;
@property(nonatomic) int enteredSeconds;
@end

@implementation BSWorkPanel

- (instancetype)initWithReadState:(NSDictionary *(^)(void))read
                           action:(void (^)(NSString *, id))action {
    self = [super init];
    if (self) {
        _read = [read copy];
        _action = [action copy];
        _enteredMinutes = 25;
        _sliderLabels = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)close {
    [self.timer invalidate];
    self.timer = nil;
    [self.panel orderOut:nil];
}

- (void)dealloc {
    [_timer invalidate];
}

- (NSTextField *)label:(NSString *)title at:(NSRect)frame in:(NSView *)view {
    NSTextField *label = [NSTextField labelWithString:title];
    label.frame = frame;
    [view addSubview:label];
    return label;
}

- (NSButton *)button:(NSString *)title key:(NSString *)key at:(NSRect)frame in:(NSView *)view {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:@selector(controlChanged:)];
    button.frame = frame;
    button.identifier = key;
    [view addSubview:button];
    return button;
}

- (void)slider:(NSString *)title key:(NSString *)key from:(NSInteger)low to:(NSInteger)high
          state:(NSDictionary *)state y:(CGFloat)y {
    [self label:title at:NSMakeRect(13, y, 124, 22) in:self.body];
    NSNumber *entry = state[key];
    NSInteger value = entry ? entry.integerValue : 100;
    NSSlider *slider = [NSSlider sliderWithValue:value minValue:low maxValue:high
        target:self action:@selector(controlChanged:)];
    slider.integerValue = value;
    slider.continuous = YES;
    slider.identifier = key;
    slider.accessibilityLabel = title;
    slider.frame = NSMakeRect(137, y + 1, 179, 20);
    [self.body addSubview:slider];
    NSTextField *percent = [self label:[NSString stringWithFormat:@"%ld%%", (long)slider.integerValue]
        at:NSMakeRect(318, y, 45, 22) in:self.body];
    percent.alignment = NSTextAlignmentRight;
    self.sliderLabels[key] = percent;
}

- (void)toggle:(NSString *)title key:(NSString *)key state:(NSDictionary *)state at:(NSRect)frame {
    NSButton *button = [NSButton checkboxWithTitle:title target:self action:@selector(controlChanged:)];
    button.frame = frame;
    button.identifier = key;
    button.state = [state[key] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    [self.body addSubview:button];
}

- (void)choice:(NSString *)title key:(NSString *)key options:(NSArray<NSString *> *)options
          state:(NSDictionary *)state y:(CGFloat)y {
    [self label:title at:NSMakeRect(13, y, 120, 22) in:self.body];
    NSSegmentedControl *control = [NSSegmentedControl segmentedControlWithLabels:options
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(controlChanged:)];
    control.frame = NSMakeRect(137, y - 1, 220, 25);
    control.identifier = key;
    control.selectedSegment = [state[key] integerValue];
    control.accessibilityLabel = title;
    [self.body addSubview:control];
}

- (void)instinct:(NSDictionary *)state {
    [self slider:@"总音量" key:@"volume" from:0 to:100 state:state y:332];
    [self slider:@"新星之声范围" key:@"wave" from:0 to:200 state:state y:297];
    [self slider:@"桌宠大小" key:@"size" from:50 to:175 state:state y:262];
    [self toggle:@"静音" key:@"muted" state:state at:NSMakeRect(13, 223, 170, 26)];
    [self toggle:@"始终置顶" key:@"pinned" state:state at:NSMakeRect(188, 223, 175, 26)];
    [self toggle:@"自行游荡" key:@"roaming" state:state at:NSMakeRect(13, 191, 170, 26)];
    [self toggle:@"登录时启动" key:@"login" state:state at:NSMakeRect(188, 191, 175, 26)];
    [self toggle:@"桌面折射" key:@"refraction" state:state at:NSMakeRect(13, 162, 170, 24)];
    [self choice:@"腿部分布" key:@"legLayout" options:@[@"辐射", @"台座"] state:state y:131];
    [self choice:@"心核风格" key:@"theme" options:@[@"晶体", @"星空"] state:state y:98];
    NSButton *find = [self button:@"找回桌宠" key:@"findPet" at:NSMakeRect(9, 10, 114, 30) in:self.body];
    find.toolTip = @"把桌宠移回当前显示器";
    [self button:@"打开废纸篓" key:@"openTrash" at:NSMakeRect(127, 10, 115, 30) in:self.body];
    [self button:@"退出桌宠" key:@"quit" at:NSMakeRect(247, 10, 118, 30) in:self.body];
    NSString *error = state[@"loginError"];
    if (error.length) {
        NSTextField *message = [self label:error at:NSMakeRect(13, 42, 350, 52) in:self.body];
        message.maximumNumberOfLines = 3;
        message.lineBreakMode = NSLineBreakByWordWrapping;
        message.textColor = NSColor.systemRedColor;
    }
}

- (NSTextField *)timeEntry:(int)value title:(NSString *)title key:(NSString *)key x:(CGFloat)x {
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(x, 282, 76, 36)];
    field.font = [NSFont monospacedDigitSystemFontOfSize:22 weight:NSFontWeightMedium];
    field.alignment = NSTextAlignmentCenter;
    field.stringValue = [NSString stringWithFormat:@"%02d", value];
    field.accessibilityLabel = title;
    field.identifier = key;
    [self.body addSubview:field];
    return field;
}

- (NSString *)clock:(NSInteger)total {
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)total / 60, (long)total % 60];
}

- (void)insight:(NSDictionary *)state {
    [self label:@"计时结束时，心核将释放一次新星之声" at:NSMakeRect(13, 332, 350, 22) in:self.body];
    NSInteger remaining = [state[@"insightRemaining"] integerValue];
    self.displayingFocus = remaining > 0;
    if (self.displayingFocus) {
        self.status = [self label:[self clock:remaining] at:NSMakeRect(13, 245, 350, 80) in:self.body];
        self.status.font = [NSFont monospacedDigitSystemFontOfSize:48 weight:NSFontWeightMedium];
        self.status.alignment = NSTextAlignmentCenter;
        [self button:@"取消本次观测" key:@"insightCancel" at:NSMakeRect(93, 196, 190, 34) in:self.body];
        return;
    }
    self.minutes = [self timeEntry:self.enteredMinutes title:@"分钟" key:@"focusMinutes" x:50];
    self.seconds = [self timeEntry:self.enteredSeconds title:@"秒" key:@"focusSeconds" x:190];
    [self label:@"分" at:NSMakeRect(137, 286, 40, 25) in:self.body];
    [self label:@"秒" at:NSMakeRect(277, 286, 40, 25) in:self.body];
    NSArray<NSNumber *> *presets = @[@5, @15, @25];
    for (NSUInteger i = 0; i < presets.count; i++) {
        NSString *title = [NSString stringWithFormat:@"%@ 分钟", presets[i]];
        NSButton *preset = [self button:title key:@"preset" at:NSMakeRect(12 + i * 117, 225, 113, 31) in:self.body];
        preset.tag = presets[i].integerValue;
    }
    NSButton *start = [self button:@"开始洞察" key:@"insightStart" at:NSMakeRect(12, 172, 350, 33) in:self.body];
    start.keyEquivalent = @"\r";
    self.status = [self label:@"" at:NSMakeRect(15, 124, 345, 30) in:self.body];
    self.status.textColor = NSColor.systemRedColor;
}

- (void)communication:(NSDictionary *)state {
    NSInteger pending = [state[@"pendingCount"] integerValue];
    NSString *title = pending ? [NSString stringWithFormat:@"请求归还（%ld）", (long)pending] : @"请求归还";
    [self button:title key:@"restoreFiles" at:NSMakeRect(12, 304, 350, 36) in:self.body];
    [self button:@"回归星之怀抱" key:@"embrace" at:NSMakeRect(12, 251, 350, 36) in:self.body];
    [self button:@"允许操控外部窗口" key:@"requestAccessibility" at:NSMakeRect(12, 188, 350, 36) in:self.body];
    [self button:@"抬起已钉住的参照" key:@"raiseReferences" at:NSMakeRect(12, 138, 350, 36) in:self.body];
    [self button:@"打开置顶参照预览…" key:@"previewReference" at:NSMakeRect(12, 88, 350, 36) in:self.body];
}

- (void)placePanel {
    NSPoint point = self.anchor;
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(point, candidate.frame)) {
            screen = candidate;
            break;
        }
    }
    NSRect visible = screen.visibleFrame;
    NSRect frame = self.panel.frame;
    frame.origin.x = MAX(NSMinX(visible), MIN(point.x + 9, NSMaxX(visible) - NSWidth(frame)));
    frame.origin.y = MAX(NSMinY(visible), MIN(point.y - NSHeight(frame), NSMaxY(visible) - NSHeight(frame)));
    [self.panel setFrame:frame display:NO];
}

- (void)render {
    NSView *container = self.panel.contentView;
    container.subviews = @[];
    self.minutes = nil;
    self.seconds = nil;
    self.status = nil;
    self.body = nil;
    [self.sliderLabels removeAllObjects];
    self.panel.titleVisibility = self.page < 0 ? NSWindowTitleHidden : NSWindowTitleVisible;
    NSSize size = self.page < 0 ? NSMakeSize(292, 190) : NSMakeSize(392, 432);
    if (!NSEqualSizes(size, container.bounds.size)) {
        [self.panel setContentSize:size];
        [self placePanel];
    }
    if (self.page >= 0) {
        NSDictionary *state = self.read() ?: @{};
        [self button:@"返回" key:@"back" at:NSMakeRect(12, 383, 82, 30) in:container];
        self.body = [[NSView alloc] initWithFrame:NSMakeRect(7, 8, 376, 360)];
        [container addSubview:self.body];
        switch (self.page) {
            case 1: [self insight:state]; break;
            case 2: [self communication:state]; break;
            default: [self instinct:state]; break;
        }
        [self.panel recalculateKeyViewLoop];
        return;
    }
    NSArray<NSString *> *titles = @[@"本能", @"洞察", @"沟通", @"压迫"];
    NSArray<NSColor *> *colors = @[
        [NSColor colorWithRed:0.93 green:0.38 blue:0.43 alpha:1],
        [NSColor colorWithRed:0.96 green:0.85 blue:0.60 alpha:1],
        [NSColor colorWithRed:0.75 green:0.52 blue:0.95 alpha:1],
        [NSColor colorWithRed:0.40 green:0.83 blue:0.72 alpha:1]
    ];
    for (NSUInteger i = 0; i < titles.count; i++) {
        NSButton *button = [self button:titles[i] key:@"page" at:NSMakeRect(14 + 138 * (i % 2), 14 + 87 * (1 - i / 2), 126, 75) in:container];
        button.tag = (NSInteger)i;
        button.bordered = NO;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 8;
        button.layer.borderWidth = 1;
        button.layer.borderColor = [colors[i] colorWithAlphaComponent:0.65].CGColor;
        button.layer.backgroundColor = [colors[i] colorWithAlphaComponent:0.23].CGColor;
        button.attributedTitle = [[NSAttributedString alloc] initWithString:titles[i] attributes:@{
            NSForegroundColorAttributeName:colors[i],
            NSFontAttributeName:[NSFont systemFontOfSize:15 weight:NSFontWeightSemibold]}];
    }
    [self.panel recalculateKeyViewLoop];
}
static BOOL BSReadTime(NSString *input, NSInteger max, NSInteger *number) {
    if (!input.length || input.length > 3 ||
        [input rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound)
        return NO;
    *number = input.integerValue;
    return *number <= max;
}

- (void)controlChanged:(NSControl *)sender {
    NSString *key = sender.identifier;
    if ([key isEqual:@"page"] && sender.tag == 3) {
        [self close];
        self.action(@"strike", nil);
        return;
    }
    if ([key isEqual:@"page"] || [key isEqual:@"back"]) {
        if (self.minutes) {
            [self.panel makeFirstResponder:nil];
            self.enteredMinutes = MIN(self.minutes.intValue, 999);
            self.enteredSeconds = MIN(self.seconds.intValue, 59);
        }
        self.page = [key isEqual:@"back"] ? -1 : sender.tag;
        [self render];
        return;
    }
    if ([key isEqual:@"preset"]) {
        self.minutes.intValue = (int)sender.tag;
        self.seconds.intValue = 0;
        self.status.stringValue = @"";
        return;
    }
    if ([key isEqual:@"insightStart"]) {
        [self.panel makeFirstResponder:nil];
        NSInteger minutes, seconds;
        if (!BSReadTime(self.minutes.stringValue, 999, &minutes) ||
            !BSReadTime(self.seconds.stringValue, 59, &seconds) || minutes + seconds == 0) {
            self.status.stringValue = @"请输入 0–999 分、0–59 秒，总时长至少 1 秒。";
            return;
        }
        self.enteredMinutes = (int)minutes;
        self.enteredSeconds = (int)seconds;
        self.action(key, @(minutes * 60 + seconds));
        [self render];
        return;
    }
    if ([sender isKindOfClass:NSSlider.class]) {
        NSInteger value = sender.integerValue;
        self.sliderLabels[key].stringValue = [NSString stringWithFormat:@"%ld%%", (long)value];
        self.action(key, @(value));
    } else if ([sender isKindOfClass:NSSegmentedControl.class]) {
        self.action(key, @([(NSSegmentedControl *)sender selectedSegment]));
        [self render];
    } else if ([@[@"muted", @"pinned", @"roaming", @"login", @"refraction"] containsObject:key]) {
        self.action(key, @([(NSButton *)sender state] == NSControlStateValueOn));
        [self render];
    } else if ([key isEqual:@"insightCancel"] || [key isEqual:@"raiseReferences"]) {
        self.action(key, nil);
        [self render];
    } else {
        [self close];
        self.action(key, nil);
    }
}

- (void)showAtScreenPoint:(NSPoint)point {
    if (!self.panel) {
        self.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 392, 432)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        self.panel.title = @"工作指令";
        self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        self.panel.level = NSStatusWindowLevel;
        self.panel.hidesOnDeactivate = NO;
        self.panel.releasedWhenClosed = NO;
        self.panel.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenAuxiliary;
    }
    self.anchor = point;
    self.page = -1;
    [self render];
    [self placePanel];
    [self.panel makeKeyAndOrderFront:nil];
    [self.timer invalidate];
    __weak BSWorkPanel *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        BSWorkPanel *panel = weakSelf;
        if (!panel || !panel.panel.isVisible) {
            [timer invalidate];
            return;
        }
        if (panel.page != 1) return;
        NSInteger remaining = [panel.read()[@"insightRemaining"] integerValue];
        if ((remaining > 0) != panel.displayingFocus) [panel render];
        else if (remaining > 0) panel.status.stringValue = [panel clock:remaining];
    }];
}

@end
