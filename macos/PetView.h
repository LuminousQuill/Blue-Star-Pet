#import <AppKit/AppKit.h>
@class BSOrbitShelf;

@protocol BSPetViewDelegate <NSObject>
- (void)petMouseDown:(NSEvent *)event;
- (void)petMouseDragged:(NSEvent *)event;
- (void)petMouseUp:(NSEvent *)event;
- (void)petRightMouseDown:(NSEvent *)event;
- (BOOL)petOfferFiles:(NSArray<NSURL *> *)urls;
@end

@interface BSPetView : NSView
@property (nonatomic, weak) id<BSPetViewDelegate> petDelegate;
@property (nonatomic) CGFloat charge;
@property (nonatomic) BOOL insightActive;
@property (nonatomic) NSInteger legLayout;
@property (nonatomic) NSPoint velocity;
@property (nonatomic) NSPoint attentionPoint;
@property (nonatomic) BOOL fixedInPlace, dragging, pressured, roaming, starryCore;
@property (nonatomic) NSInteger level;
@property (nonatomic) CGFloat resonanceCharge;
@property (nonatomic, strong) BSOrbitShelf *orbitShelf;
@property (nonatomic, readonly) NSPoint heartCenter;
- (NSInteger)partAtPoint:(NSPoint)point;
- (void)reactToLeg:(NSInteger)leg;
- (void)reactToCoreWithStrength:(CGFloat)strength;
- (NSArray<NSNumber *> *)activeFeet;
- (NSPoint)footTip:(NSInteger)foot;
- (void)setGripForFoot:(NSInteger)foot progress:(CGFloat)progress attached:(BOOL)attached;
- (void)setGripForFoot:(NSInteger)foot target:(NSPoint)target progress:(CGFloat)progress attached:(BOOL)attached;
- (void)reactToAbsorption:(NSInteger)tier;
- (void)reactToEjection;
- (void)reactToAppearance:(BOOL)appearing;
- (void)reactToBlink:(BOOL)appearing;
- (void)reactToGrandWave;
@end
