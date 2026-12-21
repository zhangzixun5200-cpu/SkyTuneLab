//
//  SAPTouchInjector.m
//  SkyAutoPlay
//

#import "SAPTouchInjector.h"
#import <objc/runtime.h>

// 私有 ivar 读写辅助：兼容不同 iOS 版本下 ivar 名称差异
static void SAPSetIvar(id obj, NSString *name, id value) {
    Ivar ivar = class_getInstanceVariable([obj class], name.UTF8String);
    if (ivar) object_setIvar(obj, ivar, value);
}
static id SAPGetIvar(id obj, NSString *name) {
    Ivar ivar = class_getInstanceVariable([obj class], name.UTF8String);
    return ivar ? object_getIvar(obj, ivar) : nil;
}
static void SAPSetCGPointIvar(id obj, NSString *name, CGPoint p) {
    Ivar ivar = class_getInstanceVariable([obj class], name.UTF8String);
    if (ivar) {
        // CGPoint 可直接写入 ivar 内存
        void *addr = (char *)obj + ivar_getOffset(ivar);
        memcpy(addr, &p, sizeof(CGPoint));
    }
}
// 标量 ivar 必须按值写入，不能写 NSNumber 对象
static void SAPSetIntegerIvar(id obj, NSString *name, NSInteger v) {
    Ivar ivar = class_getInstanceVariable([obj class], name.UTF8String);
    if (ivar) {
        void *addr = (char *)obj + ivar_getOffset(ivar);
        memcpy(addr, &v, sizeof(NSInteger));
    }
}
static void SAPSetDoubleIvar(id obj, NSString *name, double v) {
    Ivar ivar = class_getInstanceVariable([obj class], name.UTF8String);
    if (ivar) {
        void *addr = (char *)obj + ivar_getOffset(ivar);
        memcpy(addr, &v, sizeof(double));
    }
}

@interface SAPTouchInjector ()
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *activeTouches; // pitch -> tag
@property (nonatomic, assign) NSInteger nextTag;
@end

@implementation SAPTouchInjector

- (instancetype)init {
    self = [super init];
    if (self) {
        _activeTouches = [NSMutableDictionary dictionary];
        _nextTag = 1000;
        _basePitch = 60;
        _keyCount = 15;
    }
    return self;
}

#pragma mark - 映射

- (CGPoint)pointForPitch:(NSInteger)pitch {
    if (!self.calibrated || self.keyCount <= 1) return CGPointZero;
    NSInteger idx = pitch - self.basePitch;
    if (idx < 0) idx = 0;
    if (idx >= self.keyCount) idx = self.keyCount - 1;
    CGFloat span = self.keyRightX - self.keyLeftX;
    CGFloat x = self.keyLeftX + span * ((CGFloat)idx / (CGFloat)(self.keyCount - 1));
    return CGPointMake(x, self.keyY);
}

- (BOOL)ready {
    UIWindow *key = [self keyWindow];
    return self.calibrated && key != nil;
}

- (UIWindow *)keyWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                    if (w.isKeyWindow) return w;
                }
            }
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

#pragma mark - 音符级注入

- (void)noteOn:(NSInteger)pitch velocity:(NSInteger)velocity {
    if (![self ready]) return;
    NSInteger tag = self.nextTag++;
    self.activeTouches[@(pitch)] = @(tag);
    CGPoint p = [self pointForPitch:pitch];
    [self injectTouchAtPoint:p phase:UITouchPhaseBegan touchTag:tag];
}

- (void)noteOff:(NSInteger)pitch {
    if (![self ready]) return;
    NSNumber *tag = self.activeTouches[@(pitch)];
    if (!tag) return;
    [self.activeTouches removeObjectForKey:@(pitch)];
    CGPoint p = [self pointForPitch:pitch];
    [self injectTouchAtPoint:p phase:UITouchPhaseEnded touchTag:tag.integerValue];
}

- (void)releaseAll {
    NSArray<NSNumber *> *pitches = [self.activeTouches.allKeys copy];
    for (NSNumber *pitch in pitches) [self noteOff:pitch.integerValue];
}

#pragma mark - 底层触摸合成

- (void)injectTouchAtPoint:(CGPoint)point phase:(UITouchPhase)phase touchTag:(NSInteger)tag {
    UIWindow *window = [self keyWindow];
    if (!window) return;
    UIView *hitView = [window hitTest:point withEvent:nil];
    if (!hitView) hitView = window;   // 琴键区域通常能命中；兜底用 window

    UITouch *touch = [[UITouch alloc] init];
    if (!touch) return;

    // 写入触摸属性（ivar 名在不同版本基本一致；个别版本需适配）
    SAPSetIvar(touch, @"_view", hitView);
    SAPSetIvar(touch, @"_window", window);
    SAPSetCGPointIvar(touch, @"_locationInWindow", point);
    SAPSetCGPointIvar(touch, @"_previousLocationInWindow", point);
    SAPSetIntegerIvar(touch, @"_phase", (NSInteger)phase);
    SAPSetIntegerIvar(touch, @"_tapCount", 1);
    SAPSetDoubleIvar(touch, @"_timestamp", CACurrentMediaTime());
    if (@available(iOS 9.0, *)) SAPSetDoubleIvar(touch, @"_force", 1.0);
    SAPSetIntegerIvar(touch, @"_touchId", tag);

    NSMutableSet *touches = [NSMutableSet setWithObject:touch];
    UIEvent *event = [[UIEvent alloc] init];
    if (!event) return;
    SAPSetIntegerIvar(event, @"_type", (NSInteger)UIEventTypeTouches);
    SAPSetIvar(event, @"_touches", touches);
    SAPSetDoubleIvar(event, @"_timestamp", CACurrentMediaTime());
    SAPSetIvar(event, @"_window", window);

    [[UIApplication sharedApplication] sendEvent:event];
}

@end
