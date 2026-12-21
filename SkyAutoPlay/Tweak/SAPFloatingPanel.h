//
//  SAPFloatingPanel.h
//  SkyAutoPlay
//
//  浮动控制面板：曲目/进度/状态显示，播放控制、速度调节、导入/校准入口，异常提示。
//

#import <UIKit/UIKit.h>
#import "SAPScheduler.h"

@interface SAPFloatingPanel : UIView

@property (nonatomic, copy, nullable) void (^onPlayPause)(void);
@property (nonatomic, copy, nullable) void (^onStop)(void);
@property (nonatomic, copy, nullable) void (^onImport)(void);
@property (nonatomic, copy, nullable) void (^onCalibrate)(void);
@property (nonatomic, copy, nullable) void (^onSelfTest)(void);
@property (nonatomic, copy, nullable) void (^onSpeedChanged)(double speed);

- (void)setTitle:(NSString *)title;
- (void)setProgress:(double)progress;
- (void)setState:(SAPPlayState)state;
- (void)setSpeed:(double)speed;
- (void)showMessage:(NSString *)message;   // 异常/提示，2.5s 自动消失
- (void)clampToSuperview;                  // 旋转/分屏后把面板拉回可见区域
- (void)show;
- (void)hide;
@end
