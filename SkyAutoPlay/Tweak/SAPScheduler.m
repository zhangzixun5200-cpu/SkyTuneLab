//
//  SAPScheduler.m
//  SkyAutoPlay
//

#import "SAPScheduler.h"
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

@interface SAPScheduler ()
@property (nonatomic, assign) SAPPlayState state;
@property (nonatomic, strong, nullable) CADisplayLink *displayLink;
@property (nonatomic, strong) NSArray<SAPNote *> *sortedNotes;
@property (nonatomic, assign) NSUInteger noteIndex;         // 下一个待按下的音符
@property (nonatomic, assign) NSTimeInterval songTime;      // 曲谱时间轴（秒，受 speed 影响）
@property (nonatomic, assign) NSTimeInterval lastRealTime;  // 上次时间戳（CACurrentMediaTime）
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *activeOffTime; // pitch -> 抬起时刻(songTime)
@end

@implementation SAPScheduler

- (instancetype)init {
    self = [super init];
    if (self) {
        _speed = 1.0;
        _state = SAPPlayStateIdle;
        _noteIndex = 0;
        _songTime = 0;
        _activeOffTime = [NSMutableDictionary dictionary];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appWillResignActive:)
                                                     name:UIApplicationWillResignActiveNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appDidEnterBackground:)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self _invalidateDisplayLink];
}

#pragma mark - 公开控制

- (void)start {
    if (!self.score || self.score.notes.count == 0) {
        [self _reportError:@"曲谱为空，无法开始演奏。"];
        return;
    }
    [self _releaseAllNotes];
    self.sortedNotes = [self.score sortedNotes];
    self.noteIndex = 0;
    self.songTime = 0;
    self.lastRealTime = CACurrentMediaTime();
    [self setState:SAPPlayStatePlaying];
    [self _startDisplayLink];
}

- (void)pause {
    if (self.state != SAPPlayStatePlaying) return;
    // 记住当前 songTime，抬起所有按住的键，避免卡键
    [self _releaseAllNotes];
    [self _invalidateDisplayLink];
    [self setState:SAPPlayStatePaused];
}

- (void)resume {
    if (self.state != SAPPlayStatePaused) return;
    self.lastRealTime = CACurrentMediaTime();
    [self setState:SAPPlayStatePlaying];
    [self _startDisplayLink];
}

- (void)stop {
    [self _releaseAllNotes];
    [self _invalidateDisplayLink];
    self.noteIndex = 0;
    self.songTime = 0;
    [self setState:SAPPlayStateIdle];
    if (self.onProgress) self.onProgress(0.0, 0);
}

- (void)setSpeed:(double)speed {
    double clamped = MIN(MAX(speed, 0.25), 4.0);
    if (fabs(clamped - _speed) < 0.001) return;
    // 速度变化时以当前 songTime 为基准重置时间锚点，避免进度跳变
    self.lastRealTime = CACurrentMediaTime();
    _speed = clamped;
}

- (NSTimeInterval)totalDuration {
    if (!self.score) return 0;
    return [self.score secondsForTicks:[self.score totalTicks] speed:self.speed];
}

#pragma mark - 定时循环

- (void)_startDisplayLink {
    [self _invalidateDisplayLink];
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:self selector:@selector(_tick:)];
    if (@available(iOS 10.0, *)) { link.preferredFramesPerSecond = 60; }
    self.displayLink = link;
    [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)_invalidateDisplayLink {
    [self.displayLink invalidate];
    self.displayLink = nil;
}

- (void)_tick:(CADisplayLink *)link {
    if (self.state != SAPPlayStatePlaying) return;
    double now = CACurrentMediaTime();
    double delta = (now - self.lastRealTime) * self.speed;
    self.lastRealTime = now;
    self.songTime += delta;

    // 1) 触发到点的 note-on
    while (self.noteIndex < self.sortedNotes.count) {
        SAPNote *note = self.sortedNotes[self.noteIndex];
        // songTime 是"曲谱时间(score-seconds)"，与速度无关；速度只影响 songTime 推进快慢
        NSTimeInterval onTime = [self.score secondsForTicks:note.tick speed:1.0];
        if (onTime > self.songTime) break;
        if (self.onTimingSample) self.onTimingSample(note.pitch, YES, self.songTime - onTime);
        // 同一时刻、同一 pitch 的重复触发：先抬起旧的
        if (self.activeOffTime[@(note.pitch)]) {
            [self _noteOff:note.pitch];
        }
        [self _noteOn:note.pitch velocity:note.velocity];
        NSTimeInterval offTime = [self.score secondsForTicks:(note.tick + MAX(note.duration, 1)) speed:1.0];
        self.activeOffTime[@(note.pitch)] = @(offTime);
        self.noteIndex++;
    }

    // 2) 处理到点的 note-off
    NSArray<NSNumber *> *keys = [self.activeOffTime.allKeys copy];
    for (NSNumber *pitch in keys) {
        NSTimeInterval off = [self.activeOffTime[pitch] doubleValue];
        if (off <= self.songTime) {
            if (self.onTimingSample) self.onTimingSample(pitch.integerValue, NO, self.songTime - off);
            [self _noteOff:pitch.integerValue];
        }
    }

    // 3) 进度与结束判定（均以曲谱时间单位比较）
    NSTimeInterval totalScore = [self.score secondsForTicks:[self.score totalTicks] speed:1.0];
    double progress = totalScore > 0 ? MIN(self.songTime / totalScore, 1.0) : 0;
    NSInteger curTick = [self _tickAtSeconds:self.songTime];
    if (self.onProgress) self.onProgress(progress, curTick);

    if (self.noteIndex >= self.sortedNotes.count && self.activeOffTime.count == 0 && self.songTime >= totalScore) {
        [self _invalidateDisplayLink];
        [self setState:SAPPlayStateFinished];
    }
}

- (NSInteger)_tickAtSeconds:(NSTimeInterval)sec {
    if (!self.score || self.score.tempo <= 0 || self.score.ppq <= 0) return 0;
    // sec 为曲谱时间（score-seconds），不乘 speed
    double beatsPerSecond = (double)self.score.tempo / 60.0;
    return (NSInteger)(sec * beatsPerSecond * self.score.ppq);
}

#pragma mark - 触摸回调封装

- (void)_noteOn:(NSInteger)pitch velocity:(NSInteger)velocity {
    if (self.onNoteOn) self.onNoteOn(pitch, velocity);
}

- (void)_noteOff:(NSInteger)pitch {
    [self.activeOffTime removeObjectForKey:@(pitch)];
    if (self.onNoteOff) self.onNoteOff(pitch);
}

- (void)_releaseAllNotes {
    NSArray<NSNumber *> *keys = [self.activeOffTime.allKeys copy];
    for (NSNumber *pitch in keys) {
        if (self.onNoteOff) self.onNoteOff(pitch.integerValue);
    }
    [self.activeOffTime removeAllObjects];
}

#pragma mark - 状态与中断

- (void)setState:(SAPPlayState)state {
    if (_state == state) return;
    _state = state;
    if (self.onStateChange) self.onStateChange(state);
}

- (void)_reportError:(NSString *)message {
    if (self.onError) self.onError(message);
}

- (void)appWillResignActive:(NSNotification *)n {
    if (self.state == SAPPlayStatePlaying) {
        [self pause];
        [self _reportError:@"演奏已暂停（应用切换），点击继续可续播。"];
    }
}

- (void)appDidEnterBackground:(NSNotification *)n {
    if (self.state == SAPPlayStatePlaying) [self pause];
}

@end
