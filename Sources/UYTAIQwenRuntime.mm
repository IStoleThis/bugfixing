#import "UYTAIQwenRuntime.h"
#import <os/lock.h>
#include <string>
#include <vector>
#include <cstring>

#if __has_include(<llama.h>)
#include <llama.h>
#define UY_HAS_LLAMA 1
#else
#define UY_HAS_LLAMA 0
#endif

static NSString * const UYQwenRuntimeErrorDomain = @"com.uyou.ai.qwen-runtime";

@interface UYTAIQwenRuntime () {
#if UY_HAS_LLAMA
    llama_model *_model;
    llama_context *_context;
    llama_sampler *_sampler;
#endif
    dispatch_queue_t _queue;
    BOOL _loaded;
}
@end

@implementation UYTAIQwenRuntime

+ (instancetype)sharedRuntime {
    static UYTAIQwenRuntime *runtime;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ runtime = [[self alloc] init]; });
    return runtime;
}

- (instancetype)init {
    self = [super init];
    if (self) _queue = dispatch_queue_create("com.uyou.ai.qwen-inference", DISPATCH_QUEUE_SERIAL);
    return self;
}

- (BOOL)isLoaded { @synchronized (self) { return _loaded; } }

- (BOOL)loadModelAtPath:(NSString *)path error:(NSError **)error {
#if !UY_HAS_LLAMA
    if (error) *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp is not linked. Run the documented Qwen runtime build step, then rebuild the tweak."}];
    return NO;
#else
    __block BOOL success = NO;
    __block NSError *loadError = nil;
    dispatch_sync(_queue, ^{
        if (self->_model && self->_context) { success = YES; return; }
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:2 userInfo:@{NSLocalizedDescriptionKey:@"The Qwen GGUF file was not found. Download it in Qwen Local Model first."}];
            return;
        }
        llama_backend_init();
        llama_model_params modelParams = llama_model_default_params();
        modelParams.n_gpu_layers = 99;
        self->_model = llama_model_load_from_file(path.UTF8String, modelParams);
        if (!self->_model) {
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:3 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp could not load this GGUF model. Check the model file and available memory."}];
            return;
        }
        llama_context_params contextParams = llama_context_default_params();
        contextParams.n_ctx = 2048;
        contextParams.n_batch = 512;
        contextParams.n_threads = 4;
        contextParams.n_threads_batch = 4;
        self->_context = llama_init_from_model(self->_model, contextParams);
        if (!self->_context) {
            llama_model_free(self->_model);
            self->_model = nullptr;
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:4 userInfo:@{NSLocalizedDescriptionKey:@"The model loaded, but llama.cpp could not allocate an inference context. Close other apps and try again."}];
            return;
        }
        self->_sampler = llama_sampler_init_greedy();
        @synchronized (self) { self->_loaded = YES; }
        success = YES;
    });
    if (!success && error) *error = loadError;
    return success;
#endif
}

- (void)unloadModel {
#if UY_HAS_LLAMA
    dispatch_sync(_queue, ^{
        if (self->_sampler) { llama_sampler_free(self->_sampler); self->_sampler = nullptr; }
        if (self->_context) { llama_free(self->_context); self->_context = nullptr; }
        if (self->_model) { llama_model_free(self->_model); self->_model = nullptr; }
        @synchronized (self) { self->_loaded = NO; }
    });
#endif
}

- (void)generateReplyForPrompt:(NSString *)prompt completion:(void (^)(NSString *, NSError *))completion {
#if !UY_HAS_LLAMA
    NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp is not linked yet. Build the Qwen runtime and rebuild the tweak."}];
    dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
#else
    dispatch_async(_queue, ^{
        if (!self->_model || !self->_context || !self->_sampler) {
            NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:5 userInfo:@{NSLocalizedDescriptionKey:@"Load Qwen before sending a message."}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        NSString *formatted = [NSString stringWithFormat:@"<|im_start|>system\nYou are a helpful assistant inside a YouTube research workspace. Be concise and do not claim to have watched or searched a video unless the app provides that data.<|im_end|>\n<|im_start|>user\n%@<|im_end|>\n<|im_start|>assistant\n", prompt];
        const char *input = formatted.UTF8String;
        const llama_vocab *vocab = llama_model_get_vocab(self->_model);
        int32_t capacity = (int32_t)MAX(512, strlen(input) + 32);
        std::vector<llama_token> tokens((size_t)capacity);
        int32_t tokenCount = llama_tokenize(vocab, input, (int32_t)strlen(input), tokens.data(), capacity, true, true);
        if (tokenCount < 0) {
            tokens.resize((size_t)(-tokenCount));
            tokenCount = llama_tokenize(vocab, input, (int32_t)strlen(input), tokens.data(), (int32_t)tokens.size(), true, true);
        }
        if (tokenCount <= 0) {
            NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:6 userInfo:@{NSLocalizedDescriptionKey:@"Could not tokenize the prompt."}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        tokens.resize((size_t)tokenCount);
        llama_memory_clear(llama_get_memory(self->_context), true);
        llama_batch batch = llama_batch_get_one(tokens.data(), (int32_t)tokens.size());
        if (llama_decode(self->_context, batch) != 0) {
            NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:7 userInfo:@{NSLocalizedDescriptionKey:@"The prompt did not fit in the available context. Try a shorter message."}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        std::string output;
        output.reserve(2048);
        char piece[256];
        for (int i = 0; i < 384; ++i) {
            llama_token token = llama_sampler_sample(self->_sampler, self->_context, -1);
            llama_sampler_accept(self->_sampler, token);
            if (llama_vocab_is_eog(vocab, token)) break;
            int pieceLength = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, true);
            if (pieceLength > 0) output.append(piece, (size_t)pieceLength);
            llama_token next = token;
            llama_batch nextBatch = llama_batch_get_one(&next, 1);
            if (llama_decode(self->_context, nextBatch) != 0) break;
        }
        NSString *reply = [[NSString alloc] initWithBytes:output.data() length:output.size() encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(reply ?: @"", nil); });
    });
#endif
}

@end
