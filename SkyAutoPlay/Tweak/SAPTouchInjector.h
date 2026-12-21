//
//  SAPTouchInjector.h
//  SkyAutoPlay
//
//  触摸注入：合成 UITouch / UIEvent，经 UIApplication -sendEvent: 投递到游戏琴键。
//  通过 Objective-C runtime 读写私有 ivar 完成，不依赖私有头文件。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface SAPTouchInjector : NSObject

/// 琴键坐标映射（由校准步骤产生）
@property (nonatomic, assign) CGFloat keyLeftX;    // 第一个琴键（最低音）中心 X
@property (nonatomic, assign) CGFloat keyRightX;   // 最后一个琴键中心 X
@property (nonatomic, assign) CGFloat keyY;        // 琴键中心 Y（屏幕坐标）
@property (nonatomic, assign) NSInteger basePitch; // 第一个琴键对应的 MIDI 音高
@property (nonatomic, assign) NSInteger keyCount;  // 琴键总数
@property (nonatomic, assign) BOOL calibrated;

/// 注入一个音符的按下 / 抬起
- (void)noteOn:(NSInteger)pitch velocity:(NSInteger)velocity;
- (void)noteOff:(NSInteger)pitch;

/// 抬起所有当前按住的音符
- (void)releaseAll;

/// 底层：在指定屏幕坐标注入某个 phase 的触摸
- (void)injectTouchAtPoint:(CGPoint)point phase:(UITouchPhase)phase touchTag:(NSInteger)tag;

/// 当前是否处于可注入状态（已校准 + 找到游戏窗口）
- (BOOL)ready;
@end
