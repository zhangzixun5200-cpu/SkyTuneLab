//
//  SAPScheduler.h
//  SkyAutoPlay
//
//  演奏调度引擎：基于 CADisplayLink + 绝对时间补偿，按音符时值触发触摸。
//  支持 开始/暂停(续播)/停止(复位)/速度调节，处理后台中断自动暂停。
//

#import <Foundation/Foundation.h>
#import "SAPModels.h"

typedef NS_ENUM(NSInteger, SAPPlayState) {
    SAPPlayStateIdle = 0,
    SAPPlayStatePlaying,
    SAPPlayStatePaused,
    SAPPlayStateFinished
};

@interface SAPScheduler : NSObject

@property (nonatomic, strong, nullable) SAPScore *score;
@property (nonatomic, assign) double speed;          // 0.25 - 4.0
@property (nonatomic, assign, readonly) SAPPlayState state;

/// 回调
@property (nonatomic, copy, nullable) void (^onNoteOn)(NSInteger pitch, NSInteger velocity);
@property (nonatomic, copy, nullable) void (^onNoteOff)(NSInteger pitch);
@property (nonatomic, copy, nullable) void (^onProgress)(double progress, NSInteger currentTick);
@property (nonatomic, copy, nullable) void (^onStateChange)(SAPPlayState state);
@property (nonatomic, copy, nullable) void (^onError)(NSString *message);

/// 时序采样（自测/漂移统计用）：lateness 为实际触发晚于计划的时间（曲谱秒，speed=1 时即真实秒）
@property (nonatomic, copy, nullable) void (^onTimingSample)(NSInteger pitch, BOOL isOn, NSTimeInterval lateness);

- (void)start;
- (void)pause;
- (void)resume;
- (void)stop;                 // 复位到开头
- (void)setSpeed:(double)speed;

/// 当前曲谱按当前速度播放的总秒数
- (NSTimeInterval)totalDuration;

@end
