//
//  SAPParser.h
//  SkyAutoPlay
//
//  曲谱解析器：原生 JSON / 标准 MIDI(Type 0/1)
//

#import <Foundation/Foundation.h>
#import "SAPModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface SAPParseResult : NSObject
@property (nonatomic, strong, nullable) SAPScore *score;
@property (nonatomic, copy, nullable)   NSString *errorMessage;
@end

@interface SAPParser : NSObject

/// 从 JSON 数据解析曲谱
+ (SAPParseResult *)parseJSONData:(NSData *)data;

/// 从文件路径解析（自动按扩展名分发 json / mid）
+ (SAPParseResult *)parseFileAtURL:(NSURL *)url;

/// 从 MIDI 数据解析（Type 0/1，含 tempo track）
+ (SAPParseResult *)parseMIDIData:(NSData *)data;

@end

NS_ASSUME_NONNULL_END
