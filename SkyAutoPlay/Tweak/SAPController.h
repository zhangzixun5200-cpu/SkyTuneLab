//
//  SAPController.h
//  SkyAutoPlay
//
//  总协调：连接 曲谱/调度/注入/面板，处理权限、导入、校准与异常。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "SAPScheduler.h"
#import "SAPTouchInjector.h"
#import "SAPFloatingPanel.h"
#import "SAPModels.h"

@interface SAPController : NSObject

+ (instancetype)shared;

/// 由 tweak 注入完成后调用：把面板挂到当前 keyWindow
- (void)installPanel;

/// 由 Hook 的 sendEvent: 转发真实触摸，用于琴键校准
- (void)handleRealTouchAtPoint:(CGPoint)point;

@property (nonatomic, assign) BOOL calibrating;
@end
