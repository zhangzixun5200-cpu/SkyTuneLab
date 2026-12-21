//
//  SAPModels.h
//  SkyAutoPlay
//
//  曲谱数据模型：Note（音符） / Score（曲谱）
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 单个音符
@interface SAPNote : NSObject <NSSecureCoding>
@property (nonatomic, assign) NSInteger pitch;      // MIDI 音高 0-127
@property (nonatomic, assign) NSInteger tick;       // 起始 tick（相对曲谱开头）
@property (nonatomic, assign) NSInteger duration;   // 持续 tick 数
@property (nonatomic, assign) NSInteger velocity;   // 力度 1-127

- (instancetype)initWithPitch:(NSInteger)pitch
                         tick:(NSInteger)tick
                     duration:(NSInteger)duration
                     velocity:(NSInteger)velocity;
@end

/// 曲谱
@interface SAPScore : NSObject <NSSecureCoding>
@property (nonatomic, copy)   NSString *title;
@property (nonatomic, assign) NSInteger ppq;        // 每拍 tick 数（默认 480）
@property (nonatomic, assign) NSInteger tempo;      // BPM（默认 120）
@property (nonatomic, copy)   NSString *instrument; // piano / guitar / harp ...
@property (nonatomic, strong) NSArray<SAPNote *> *notes;

/// 归一化后的音符（按 tick 升序），供调度器使用
- (NSArray<SAPNote *> *)sortedNotes;

/// 曲谱总 tick 数（最后一个音符结束）
- (NSInteger)totalTicks;

/// 将 tick 换算为秒（考虑 tempo 与 ppq）
- (NSTimeInterval)secondsForTicks:(NSInteger)ticks speed:(double)speed;
@end

NS_ASSUME_NONNULL_END
