#import "KataGoBridge.h"

#include <atomic>
#include <condition_variable>
#include <deque>
#include <exception>
#include <functional>
#include <iostream>
#include <memory>
#include <mutex>
#include <streambuf>
#include <string>
#include <thread>
#include <vector>

#if defined(KATAGO_LINKED) && KATAGO_LINKED
namespace MainCmds {
int analysis(const std::vector<std::string>& args);
}

// KataGo 将这 4 个版本信息函数定义在 main.cpp 中；iOS 静态库排除了 main.cpp 避免入口冲突，在此提供实现
namespace Version {
std::string getKataGoVersion() { return "1.19.0-ios-metal"; }
std::string getKataGoVersionForHelp() { return "KataGo v1.19.0 (iOS Metal GPU)"; }
std::string getKataGoVersionFullInfo() { return "KataGo v1.19.0 (Go Coach iOS Metal MPSGraph)"; }
std::string getGitRevision() { return "<omitted>"; }
}
#endif

namespace {

/// 线程安全输入流缓冲区：Swift 侧写入 JSON 行，KataGo `std::getline(std::cin, line)` 阻塞读取
class ThreadSafeInputStreamBuf : public std::streambuf {
public:
    void pushLine(const std::string& line) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            if (closed_) return;
            queue_.push_back(line + "\n");
        }
        cv_.notify_one();
    }

    void close() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            closed_ = true;
        }
        cv_.notify_all();
    }

protected:
    int_type underflow() override {
        if (gptr() < egptr()) {
            return traits_type::to_int_type(*gptr());
        }

        std::unique_lock<std::mutex> lock(mutex_);
        cv_.wait(lock, [this]() { return !queue_.empty() || closed_; });

        if (queue_.empty()) {
            return traits_type::eof();
        }

        currentChunk_ = std::move(queue_.front());
        queue_.pop_front();
        setg(&currentChunk_[0], &currentChunk_[0], &currentChunk_[0] + currentChunk_.size());
        return traits_type::to_int_type(*gptr());
    }

private:
    std::mutex mutex_;
    std::condition_variable cv_;
    std::deque<std::string> queue_;
    std::string currentChunk_;
    bool closed_ = false;
};

/// 线程安全输出流缓冲区：捕获 KataGo `std::cout << json << endl`，按行回调给 Swift
class LineCallbackOutputStreamBuf : public std::streambuf {
public:
    using Callback = std::function<void(const std::string&)>;

    explicit LineCallbackOutputStreamBuf(Callback cb) : callback_(std::move(cb)) {}

protected:
    int_type overflow(int_type ch) override {
        if (ch == traits_type::eof()) {
            return traits_type::not_eof(ch);
        }
        std::lock_guard<std::mutex> lock(mutex_);
        char c = static_cast<char>(ch);
        if (c == '\n') {
            emitLocked();
        } else if (c != '\r') {
            buffer_.push_back(c);
        }
        return ch;
    }

    std::streamsize xsputn(const char* s, std::streamsize count) override {
        std::lock_guard<std::mutex> lock(mutex_);
        for (std::streamsize i = 0; i < count; ++i) {
            char c = s[i];
            if (c == '\n') {
                emitLocked();
            } else if (c != '\r') {
                buffer_.push_back(c);
            }
        }
        return count;
    }

    int sync() override {
        std::lock_guard<std::mutex> lock(mutex_);
        if (!buffer_.empty()) {
            emitLocked();
        }
        return 0;
    }

private:
    void emitLocked() {
        if (buffer_.empty()) return;
        std::string line = std::move(buffer_);
        buffer_.clear();
        if (callback_) {
            callback_(line);
        }
    }

    std::mutex mutex_;
    std::string buffer_;
    Callback callback_;
};

/// 清理上次运行可能残留在沙盒 tmp 下的 CoreML 临时编译包，避免占用 iPhone 存储空间
void cleanupStaleCoreMLTempBundles() {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpDir = NSTemporaryDirectory();
    NSString *kataCoreMLDir = [tmpDir stringByAppendingPathComponent:@"katago_coreml"];
    if ([fm fileExistsAtPath:kataCoreMLDir]) {
        [fm removeItemAtPath:kataCoreMLDir error:nil];
    }
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:tmpDir error:nil];
    for (NSString *name in items) {
        if ([name hasSuffix:@".mlmodelc"] && [name hasPrefix:@"model_"]) {
            [fm removeItemAtPath:[tmpDir stringByAppendingPathComponent:name] error:nil];
        }
    }
}

} // namespace

@implementation KataGoBridge {
    std::unique_ptr<ThreadSafeInputStreamBuf> _inBuf;
    std::unique_ptr<LineCallbackOutputStreamBuf> _outBuf;
    std::thread _engineThread;
    std::atomic<bool> _running;
    std::mutex _lifecycleMutex;
}

+ (BOOL)isEngineLinked {
#if defined(KATAGO_LINKED) && KATAGO_LINKED
    return YES;
#else
    return NO;
#endif
}

+ (instancetype)shared {
    static KataGoBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[KataGoBridge alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _running.store(false);
    }
    return self;
}

- (BOOL)isRunning {
    return _running.load();
}

- (BOOL)startWithModelPath:(NSString *)modelPath
                configPath:(NSString *)configPath
                    onLine:(void (^)(NSString *jsonLine))onLine
                  onStatus:(void (^)(NSString *status, BOOL isError))onStatus {
#if defined(KATAGO_LINKED) && KATAGO_LINKED
    std::lock_guard<std::mutex> lock(_lifecycleMutex);
    if (_running.load()) {
        return YES;
    }

    if (![[NSFileManager defaultManager] fileExistsAtPath:modelPath]) {
        if (onStatus) {
            onStatus([NSString stringWithFormat:@"未找到权重文件：%@", modelPath.lastPathComponent], YES);
        }
        return NO;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:configPath]) {
        if (onStatus) {
            onStatus([NSString stringWithFormat:@"未找到配置文件：%@", configPath.lastPathComponent], YES);
        }
        return NO;
    }

    cleanupStaleCoreMLTempBundles();

    std::string cppModel = [modelPath UTF8String];
    std::string cppConfig = [configPath UTF8String];

    _inBuf = std::make_unique<ThreadSafeInputStreamBuf>();
    void (^lineBlock)(NSString *) = [onLine copy];
    void (^statusBlock)(NSString *, BOOL) = [onStatus copy];

    _outBuf = std::make_unique<LineCallbackOutputStreamBuf>([lineBlock](const std::string& line) {
        @autoreleasepool {
            if (lineBlock) {
                NSString *nsLine = [NSString stringWithUTF8String:line.c_str()];
                if (nsLine) {
                    lineBlock(nsLine);
                }
            }
        }
    });

    _running.store(true);
    if (statusBlock) {
        statusBlock(@"正在初始化 KataGo Metal GPU + ANE 引擎…", NO);
    }

    ThreadSafeInputStreamBuf *inBufPtr = _inBuf.get();
    LineCallbackOutputStreamBuf *outBufPtr = _outBuf.get();

    _engineThread = std::thread([self, cppModel, cppConfig, inBufPtr, outBufPtr, statusBlock]() {
        @autoreleasepool {
            std::streambuf *oldCin = std::cin.rdbuf(inBufPtr);
            std::streambuf *oldCout = std::cout.rdbuf(outBufPtr);

            try {
                std::vector<std::string> args = {
                    "analysis",
                    "-model", cppModel,
                    "-config", cppConfig,
                    "-quit-without-waiting"
                };

                if (statusBlock) {
                    statusBlock(@"正在装载权重与编译 Metal/ANE 算子…", NO);
                }

                int rc = MainCmds::analysis(args);
                if (rc != 0 && statusBlock) {
                    statusBlock([NSString stringWithFormat:@"KataGo 异常退出 (code=%d)", rc], YES);
                }
            } catch (const std::exception& e) {
                if (statusBlock) {
                    NSString *msg = [NSString stringWithUTF8String:e.what()];
                    statusBlock([NSString stringWithFormat:@"KataGo 运行异常：%@", msg ?: @"未知错误"], YES);
                }
            } catch (...) {
                if (statusBlock) {
                    statusBlock(@"KataGo 发生未知 C++ 异常", YES);
                }
            }

            std::cin.rdbuf(oldCin);
            std::cout.rdbuf(oldCout);
            _running.store(false);
        }
    });

    return YES;
#else
    if (onStatus) {
        onStatus(@"当前为演示模式（尚未运行 setup_katago_ios.sh 编译链接 KataGo 静态库）", NO);
    }
    return NO;
#endif
}

- (void)sendJSONLine:(NSString *)jsonLine {
    if (!_running.load() || !_inBuf) return;
    std::string cppLine = [jsonLine UTF8String];
    _inBuf->pushLine(cppLine);
}

- (void)stop {
    std::lock_guard<std::mutex> lock(_lifecycleMutex);
    if (_inBuf) {
        _inBuf->close();
    }
    if (_engineThread.joinable()) {
        _engineThread.join();
    }
    _inBuf.reset();
    _outBuf.reset();
    _running.store(false);
}

- (void)dealloc {
    [self stop];
}

@end
