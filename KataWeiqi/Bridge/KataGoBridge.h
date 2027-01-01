#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Objective-C++ 桥接层：在 iOS 进程内以线程方式嵌入运行 KataGo Analysis Engine (Metal GPU + CoreML/ANE)
@interface KataGoBridge : NSObject

/// 编译期是否已链接真实 KataGo 静态库（运行 scripts/setup_katago_ios.sh 后为 YES）
@property (class, nonatomic, readonly) BOOL isEngineLinked;

/// 当前引擎线程是否处于运行中
@property (nonatomic, readonly) BOOL isRunning;

+ (instancetype)shared;

/// 启动内嵌 KataGo 分析引擎
/// @param modelPath 本地 .bin.gz 权重文件绝对路径
/// @param configPath 本地 katago_ios.cfg 配置文件绝对路径
/// @param onLine 引擎每输出一行 JSON 响应时在后台线程回调
/// @param onStatus 状态文本或错误回调
- (BOOL)startWithModelPath:(NSString *)modelPath
                configPath:(NSString *)configPath
                    onLine:(void (^)(NSString *jsonLine))onLine
                  onStatus:(void (^)(NSString *status, BOOL isError))onStatus;

/// 发送单行 JSON 查询给 KataGo Analysis Engine
- (void)sendJSONLine:(NSString *)jsonLine;

/// 优雅停止引擎线程并释放模型资源
- (void)stop;

@end

NS_ASSUME_NONNULL_END
