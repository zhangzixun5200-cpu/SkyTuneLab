//
//  SAPParser.m
//  SkyAutoPlay
//

#import "SAPParser.h"
#include <string.h>

@implementation SAPParseResult
@end

@implementation SAPParser

#pragma mark - 分发

+ (SAPParseResult *)parseFileAtURL:(NSURL *)url {
    SAPParseResult *result = [SAPParseResult new];
    NSError *err = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&err];
    if (!data) {
        result.errorMessage = [NSString stringWithFormat:@"无法读取文件：%@", err.localizedDescription ?: @"未知错误"];
        return result;
    }
    NSString *ext = url.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"json"]) {
        return [self parseJSONData:data];
    } else if ([ext isEqualToString:@"mid"] || [ext isEqualToString:@"midi"]) {
        return [self parseMIDIData:data];
    }
    result.errorMessage = [NSString stringWithFormat:@"不支持的曲谱格式：.%@", ext];
    return result;
}

#pragma mark - JSON

+ (SAPParseResult *)parseJSONData:(NSData *)data {
    SAPParseResult *result = [SAPParseResult new];
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (!obj || ![obj isKindOfClass:[NSDictionary class]]) {
        result.errorMessage = [NSString stringWithFormat:@"曲谱 JSON 解析失败：%@", err.localizedDescription ?: @"根节点不是对象"];
        return result;
    }
    NSDictionary *dict = (NSDictionary *)obj;
    NSArray *notesArr = dict[@"notes"];
    if (![notesArr isKindOfClass:[NSArray class]]) {
        result.errorMessage = @"曲谱格式错误：缺少 notes 数组。";
        return result;
    }

    SAPScore *score = [SAPScore new];
    score.title = [dict[@"title"] isKindOfClass:[NSString class]] ? dict[@"title"] : @"未命名";
    NSInteger ppq = [dict[@"ppq"] integerValue];
    score.ppq = ppq > 0 ? ppq : 480;
    NSInteger tempo = [dict[@"tempo"] integerValue];
    score.tempo = tempo > 0 ? tempo : 120;
    if ([dict[@"instrument"] isKindOfClass:[NSString class]]) score.instrument = dict[@"instrument"];

    NSMutableArray *notes = [NSMutableArray arrayWithCapacity:notesArr.count];
    NSUInteger idx = 0;
    for (id item in notesArr) {
        idx++;
        if (![item isKindOfClass:[NSDictionary class]]) {
            result.errorMessage = [NSString stringWithFormat:@"曲谱格式错误：第 %lu 个音符不是对象。", (unsigned long)idx];
            return result;
        }
        NSDictionary *nd = (NSDictionary *)item;
        id pitch = nd[@"pitch"];
        id tick  = nd[@"tick"];
        id dur   = nd[@"duration"];
        if (!pitch || !tick || !dur) {
            result.errorMessage = [NSString stringWithFormat:@"曲谱格式错误：第 %lu 个音符缺少 pitch/tick/duration。", (unsigned long)idx];
            return result;
        }
        NSInteger v = [nd[@"velocity"] integerValue];
        if (v <= 0) v = 90;
        SAPNote *note = [[SAPNote alloc] initWithPitch:[pitch integerValue]
                                                   tick:[tick integerValue]
                                               duration:[dur integerValue]
                                               velocity:v];
        [notes addObject:note];
    }
    score.notes = notes;
    result.score = score;
    return result;
}

#pragma mark - MIDI（轻量解析器）

// 读取变长长度（VLQ）
static UInt32 SAPReadVLQ(const uint8_t *bytes, NSUInteger len, NSUInteger *ioOffset) {
    UInt32 value = 0;
    NSUInteger off = *ioOffset;
    while (off < len) {
        uint8_t b = bytes[off++];
        value = (value << 7) | (b & 0x7F);
        if (!(b & 0x80)) break;
    }
    *ioOffset = off;
    return value;
}

static UInt16 SAPBE16(const uint8_t *b) { return (UInt16)((b[0] << 8) | b[1]); }
static UInt32 SAPBE32(const uint8_t *b) { return ((UInt32)b[0] << 24) | ((UInt32)b[1] << 16) | ((UInt32)b[2] << 8) | b[3]; }

+ (SAPParseResult *)parseMIDIData:(NSData *)data {
    SAPParseResult *result = [SAPParseResult new];
    const uint8_t *b = data.bytes;
    NSUInteger len = data.length;
    if (len < 14 || memcmp(b, "MThd", 4) != 0) {
        result.errorMessage = @"不是有效的 MIDI 文件（缺少 MThd）。";
        return result;
    }
    UInt32 headerLen = SAPBE32(b + 4);
    UInt16 format = SAPBE16(b + 8);
    UInt16 ntrks = SAPBE16(b + 10);
    UInt16 division = SAPBE16(b + 12);
    if (format > 1) {
        result.errorMessage = @"该 MIDI 格式暂不支持（仅支持 Type 0/1）。";
        return result;
    }
    if (!(division & 0x8000)) {
        // 以 ppq 为单位
    } else {
        result.errorMessage = @"该 MIDI 使用 SMPTE 时间码，暂不支持，请导出为 PPQ 格式。";
        return result;
    }
    NSUInteger ppq = division;

    NSUInteger pos = 8 + headerLen;
    NSMutableArray *notes = [NSMutableArray array];       // SAPNote
    NSMutableDictionary *pending = [NSMutableDictionary dictionary]; // pitch -> (startTick, velocity)
    __block NSInteger tempo = 500000; // microseconds per beat
    NSMutableArray *tempoEvents = [NSMutableArray array]; // @{tick:@(usPerBeat)}

    for (UInt16 t = 0; t < ntrks; t++) {
        if (pos + 8 > len || memcmp(b + pos, "MTrk", 4) != 0) {
            result.errorMessage = @"MIDI 轨道损坏（缺少 MTrk）。";
            return result;
        }
        UInt32 trkLen = SAPBE32(b + pos + 4);
        NSUInteger p = pos + 8;
        NSUInteger end = p + trkLen;
        if (end > len) { result.errorMessage = @"MIDI 轨道长度越界。"; return result; }
        UInt32 absTick = 0;
        uint8_t runningStatus = 0;

        while (p < end) {
            UInt32 delta = SAPReadVLQ(b, end, &p);
            absTick += delta;
            if (p >= end) break;
            uint8_t status = b[p];
            if (status & 0x80) {
                runningStatus = status;
                p++;
            } else {
                status = runningStatus;
                if (status == 0) { result.errorMessage = @"MIDI 运行状态错误。"; return result; }
            }
            uint8_t type = status & 0xF0;
            uint8_t ch = status & 0x0F;

            if (status == 0xFF) { // meta
                uint8_t metaType = b[p++];
                UInt32 l = SAPReadVLQ(b, end, &p);
                if (metaType == 0x51 && l == 3) {
                    tempo = ((UInt32)b[p] << 16) | ((UInt32)b[p+1] << 8) | b[p+2];
                    [tempoEvents addObject:@{@"tick":@(absTick), @"tempo":@(tempo)}];
                }
                p += l;
                continue;
            }
            if (status == 0xF0 || status == 0xF7) { // sysex
                UInt32 l = SAPReadVLQ(b, end, &p);
                p += l;
                continue;
            }

            if (type == 0x90) { // note on
                if (p + 1 >= end) break;
                uint8_t pitch = b[p++], vel = b[p++];
                if (vel > 0) {
                    pending[@(pitch)] = @{@"tick":@(absTick), @"vel":@(vel)};
                } else {
                    // note on vel=0 等同 note off
                    NSDictionary *st = pending[@(pitch)];
                    if (st) {
                        NSInteger stTick = [st[@"tick"] integerValue];
                        [notes addObject:[[SAPNote alloc] initWithPitch:pitch
                                                                    tick:stTick
                                                                duration:(NSInteger)(absTick - stTick)
                                                                velocity:[st[@"vel"] integerValue]]];
                        [pending removeObjectForKey:@(pitch)];
                    }
                }
            } else if (type == 0x80) { // note off
                if (p + 1 >= end) break;
                uint8_t pitch = b[p++]; p++; // velocity 忽略
                NSDictionary *st = pending[@(pitch)];
                if (st) {
                    NSInteger stTick = [st[@"tick"] integerValue];
                    [notes addObject:[[SAPNote alloc] initWithPitch:pitch
                                                                tick:stTick
                                                            duration:(NSInteger)(absTick - stTick)
                                                            velocity:[st[@"vel"] integerValue]]];
                    [pending removeObjectForKey:@(pitch)];
                }
            } else if (type == 0xA0 || type == 0xB0 || type == 0xE0) {
                p += 2;
            } else if (type == 0xC0 || type == 0xD0) {
                p += 1;
            } else {
                result.errorMessage = @"MIDI 含未知事件，解析中止。";
                return result;
            }
        }
        pos = end;
    }

    SAPScore *score = [SAPScore new];
    score.title = @"导入的 MIDI";
    score.ppq = ppq;
    // 取第一个 tempo 事件换算 BPM
    NSInteger firstTempo = tempo;
    if (tempoEvents.count) firstTempo = [tempoEvents[0][@"tempo"] integerValue];
    score.tempo = firstTempo > 0 ? (NSInteger)(60000000.0 / firstTempo) : 120;
    score.notes = notes;
    result.score = score;
    return result;
}

@end
