//
//  SAPModels.m
//  SkyAutoPlay
//

#import "SAPModels.h"

@implementation SAPNote

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithPitch:(NSInteger)pitch
                         tick:(NSInteger)tick
                     duration:(NSInteger)duration
                     velocity:(NSInteger)velocity {
    self = [super init];
    if (self) {
        _pitch = pitch;
        _tick = tick;
        _duration = duration;
        _velocity = velocity;
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInteger:self.pitch forKey:@"pitch"];
    [coder encodeInteger:self.tick forKey:@"tick"];
    [coder encodeInteger:self.duration forKey:@"duration"];
    [coder encodeInteger:self.velocity forKey:@"velocity"];
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (self) {
        _pitch = [coder decodeIntegerForKey:@"pitch"];
        _tick = [coder decodeIntegerForKey:@"tick"];
        _duration = [coder decodeIntegerForKey:@"duration"];
        _velocity = [coder decodeIntegerForKey:@"velocity"];
    }
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<Note p=%ld t=%ld d=%ld v=%ld>",
            (long)_pitch, (long)_tick, (long)_duration, (long)_velocity];
}
@end


@implementation SAPScore

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)init {
    self = [super init];
    if (self) {
        _title = @"未命名";
        _ppq = 480;
        _tempo = 120;
        _instrument = @"piano";
        _notes = @[];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.title forKey:@"title"];
    [coder encodeInteger:self.ppq forKey:@"ppq"];
    [coder encodeInteger:self.tempo forKey:@"tempo"];
    [coder encodeObject:self.instrument forKey:@"instrument"];
    [coder encodeObject:self.notes forKey:@"notes"];
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (self) {
        _title = [coder decodeObjectOfClass:[NSString class] forKey:@"title"] ?: @"未命名";
        _ppq = [coder decodeIntegerForKey:@"ppq"] ?: 480;
        _tempo = [coder decodeIntegerForKey:@"tempo"] ?: 120;
        _instrument = [coder decodeObjectOfClass:[NSString class] forKey:@"instrument"] ?: @"piano";
        _notes = [coder decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class], [SAPNote class]]]
                                       forKey:@"notes"] ?: @[];
    }
    return self;
}

- (NSArray<SAPNote *> *)sortedNotes {
    return [self.notes sortedArrayUsingComparator:^NSComparisonResult(SAPNote *a, SAPNote *b) {
        if (a.tick < b.tick) return NSOrderedAscending;
        if (a.tick > b.tick) return NSOrderedDescending;
        return NSOrderedSame;
    }];
}

- (NSInteger)totalTicks {
    NSInteger maxTick = 0;
    for (SAPNote *n in self.notes) {
        NSInteger end = n.tick + n.duration;
        if (end > maxTick) maxTick = end;
    }
    return maxTick;
}

- (NSTimeInterval)secondsForTicks:(NSInteger)ticks speed:(double)speed {
    if (self.ppq <= 0 || self.tempo <= 0 || speed <= 0) return 0;
    double beatsPerSecond = (double)self.tempo / 60.0 * speed;
    double beats = (double)ticks / (double)self.ppq;
    return beats / beatsPerSecond;
}
@end
