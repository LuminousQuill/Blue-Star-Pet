#import "../WorkPanel.h"
#include <assert.h>

static NSControl *BSFindControl(NSView *view, NSString *key, NSInteger tag) {
    if ([view isKindOfClass:NSControl.class] && [view.identifier isEqual:key] &&
        (tag < 0 || [(NSControl *)view tag] == tag)) return (NSControl *)view;
    for (NSView *child in view.subviews) {
        NSControl *match = BSFindControl(child, key, tag);
        if (match) return match;
    }
    return nil;
}

static void BSDispatch(NSControl *control) {
    assert(control && control.enabled);
    assert([control sendAction:control.action to:control.target]);
}

void BSRunWorkChecks(void) {
    NSMutableDictionary *state = [@{
        @"size":@100, @"volume":@32, @"wave":@180, @"pendingCount":@2
    } mutableCopy];
    NSMutableArray<NSString *> *events = [NSMutableArray array];
    BSWorkPanel *panel = [[BSWorkPanel alloc] initWithReadState:^NSDictionary *{ return state; }
        action:^(NSString *action, id value) {
            [events addObject:action];
            if (value) state[action] = value;
            if ([action isEqual:@"insightStart"]) state[@"insightRemaining"] = value;
            if ([action isEqual:@"insightCancel"]) [state removeObjectForKey:@"insightRemaining"];
        }];
    NSPoint anchor = NSMakePoint(NSMidX(NSScreen.screens.firstObject.frame), NSMidY(NSScreen.screens.firstObject.frame));
    [panel showAtScreenPoint:anchor];
    NSWindow *window = nil;
    for (NSWindow *candidate in NSApp.windows) {
        if (BSFindControl(candidate.contentView, @"page", 0)) {
            window = candidate;
            break;
        }
    }
    assert(window.isVisible);
    NSView *content = window.contentView;
    NSSlider *volume = (NSSlider *)BSFindControl(content, @"volume", -1);
    NSSlider *wave = (NSSlider *)BSFindControl(content, @"wave", -1);
    NSSlider *size = (NSSlider *)BSFindControl(content, @"size", -1);
    assert(volume.integerValue == 32 && volume.maxValue == 100 && volume.minValue == 0);
    assert(wave.integerValue == 180 && wave.maxValue == 200 && wave.minValue == 0);
    assert(size.integerValue == 100 && size.maxValue > size.minValue);
    volume.integerValue = 77;
    BSDispatch(volume);
    assert([state[@"volume"] intValue] == 77);

    for (NSString *key in @[@"muted", @"pinned", @"roaming", @"login", @"refraction"]) {
        NSButton *toggle = (NSButton *)BSFindControl(content, key, -1);
        toggle.state = NSControlStateValueOn;
        BSDispatch(toggle);
        assert([state[key] boolValue]);
    }
    for (NSString *key in @[@"legLayout", @"theme"]) {
        NSSegmentedControl *choice = (NSSegmentedControl *)BSFindControl(content, key, -1);
        choice.selectedSegment = 1;
        BSDispatch(choice);
        assert([state[key] intValue] == 1);
    }

    BSDispatch(BSFindControl(content, @"page", 1));
    BSDispatch(BSFindControl(content, @"preset", 5));
    BSDispatch(BSFindControl(content, @"insightStart", -1));
    assert([state[@"insightRemaining"] intValue] == 300);
    BSDispatch(BSFindControl(content, @"insightCancel", -1));
    assert(!state[@"insightRemaining"]);
    NSTextField *minutes = (NSTextField *)BSFindControl(content, @"focusMinutes", -1);
    NSTextField *seconds = (NSTextField *)BSFindControl(content, @"focusSeconds", -1);
    minutes.stringValue = @"1";
    seconds.stringValue = @"60";
    BSDispatch(BSFindControl(content, @"insightStart", -1));
    assert(!state[@"insightRemaining"]);
    seconds.stringValue = @"9";
    BSDispatch(BSFindControl(content, @"insightStart", -1));
    assert([state[@"insightRemaining"] intValue] == 69);
    BSDispatch(BSFindControl(content, @"insightCancel", -1));
    BSDispatch(BSFindControl(content, @"page", 2));
    BSDispatch(BSFindControl(content, @"restoreFiles", -1));
    assert([events.lastObject isEqual:@"restoreFiles"] && !window.isVisible);
    [panel showAtScreenPoint:anchor];
    BSDispatch(BSFindControl(content, @"embrace", -1));
    assert([events.lastObject isEqual:@"embrace"]);
    [panel showAtScreenPoint:anchor];
    BSDispatch(BSFindControl(content, @"page", 3));
    BSDispatch(BSFindControl(content, @"strike", -1));
    assert([events.lastObject isEqual:@"strike"]);
    [panel showAtScreenPoint:anchor];
    BSDispatch(BSFindControl(content, @"page", 2));
    for (NSString *key in @[@"raiseReferences", @"requestAccessibility", @"previewReference"]) {
        [panel showAtScreenPoint:anchor];
        BSDispatch(BSFindControl(content, key, -1));
        assert([events.lastObject isEqual:key]);
    }
    [panel showAtScreenPoint:anchor];
    BSDispatch(BSFindControl(content, @"page", 0));
    for (NSString *key in @[@"findPet", @"openTrash", @"quit"]) {
        [panel showAtScreenPoint:anchor];
        BSDispatch(BSFindControl(content, key, -1));
        assert([events.lastObject isEqual:key]);
    }
    [panel close];
}



