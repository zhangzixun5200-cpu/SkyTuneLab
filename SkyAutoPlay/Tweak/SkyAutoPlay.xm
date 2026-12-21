//
//  SkyAutoPlay.xm
//  Logos 主入口：
//   1) 游戏激活时安装浮动面板
//   2) Hook sendEvent: 捕获真实触摸（仅用于琴键校准）
//   3) 不干扰正常演奏的注入事件
//

#import <UIKit/UIKit.h>
#import "SAPController.h"

%hook UIApplication

- (void)applicationDidBecomeActive:(UIApplication *)application {
    %orig;
    // 延迟到下一个 runloop，确保 keyWindow 已就绪
    dispatch_async(dispatch_get_main_queue(), ^{
        [[SAPController shared] installPanel];
    });
}

- (void)sendEvent:(UIEvent *)event {
    %orig;
    if (event.type == UIEventTypeTouches) {
        NSSet *touches = [event allTouches];
        for (UITouch *t in touches) {
            if (t.phase == UITouchPhaseBegan) {
                // locationInView:nil → 窗口坐标，与校准/注入坐标一致
                CGPoint p = [t locationInView:nil];
                [[SAPController shared] handleRealTouchAtPoint:p];
            }
        }
    }
}

%end

%ctor {
    NSLog(@"[SkyAutoPlay] tweak loaded (iOS %@)", [UIDevice currentDevice].systemVersion);
}
