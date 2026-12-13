#import "UYTAIQwenRuntime.h"
#import <os/lock.h>
#include <string>
#include <vector>
#include <cstring>

#if __has_include(<llama.h>) && __has_include(<mtmd.h>) && __has_include(<mtmd-helper.h>)
#include <llama.h>
#include <mtmd.h>
#include <mtmd-helper.h>
#define UY_HAS_LLAMA_VISION 1
#else
#define UY_HAS_LLAMA_VISION 0
#endif

static NSString * const UYQwenRuntimeErrorDomain = @"com.uyou.ai.qwen-runtime";

@interface UYTAIQwenRuntime () {
#if UY_HAS_LLAMA_VISION
    llama_model *_model;
    llama_context *_context;
    llama_sampler *_sampler;
    mtmd_context *_vision;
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
    if (self) _queue = dispatch_queue_create("com.uyou.ai.qwen-vision-inference", DISPATCH_QUEUE_SERIAL);
    return self;
}

- (BOOL)isLoaded { @synchronized (self) { return _loaded; } }

- (BOOL)loadModelAtPath:(NSString *)path visionProjectorPath:(NSString *)projectorPath error:(NSError **)error {
#if !UY_HAS_LLAMA_VISION
    if (error) *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:@"The llama.cpp multimodal framework is not linked. Build the iOS framework with libmtmd enabled, then rebuild the tweak."}];
    return NO;
#else
    __block BOOL success = NO;
    __block NSError *loadError = nil;
    dispatch_sync(_queue, ^{
        if (self->_model && self->_context && self->_vision) { success = YES; return; }
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:path] || ![fm fileExistsAtPath:projectorPath]) {
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:2 userInfo:@{NSLocalizedDescriptionKey:@"The Qwen3-VL model or vision encoder is missing. Download both files in Qwen Vision Model first."}];
            return;
        }
        llama_backend_init();
        llama_model_params modelParams = llama_model_default_params();
        modelParams.n_gpu_layers = 99;
        self->_model = llama_model_load_from_file(path.UTF8String, modelParams);
        if (!self->_model) {
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:3 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp could not load Qwen3-VL. Check free memory and the model file."}];
            return;
        }
        llama_context_params contextParams = llama_context_default_params();
        contextParams.n_ctx = 4096;
        contextParams.n_batch = 512;
        contextParams.n_threads = 4;
        contextParams.n_threads_batch = 4;
        self->_context = llama_init_from_model(self->_model, contextParams);
        if (!self->_context) {
            llama_model_free(self->_model);
            self->_model = nullptr;
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:4 userInfo:@{NSLocalizedDescriptionKey:@"Qwen3-VL loaded, but the inference context could not be allocated. Close other apps and try again."}];
            return;
        }
        mtmd_context_params visionParams = mtmd_context_params_default();
        visionParams.use_gpu = true;
        visionParams.n_threads = 4;
        visionParams.warmup = false;
        self->_vision = mtmd_init_from_file(projectorPath.UTF8String, self->_model, visionParams);
        if (!self->_vision || !mtmd_support_vision(self->_vision)) {
            if (self->_vision) { mtmd_free(self->_vision); self->_vision = nullptr; }
            llama_free(self->_context); self->_context = nullptr;
            llama_model_free(self->_model); self->_model = nullptr;
            loadError = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:5 userInfo:@{NSLocalizedDescriptionKey:@"The Qwen3-VL vision encoder could not be initialized. The model and projector must be matching versions."}];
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
#if UY_HAS_LLAMA_VISION
    dispatch_sync(_queue, ^{
        if (self->_sampler) { llama_sampler_free(self->_sampler); self->_sampler = nullptr; }
        if (self->_vision) { mtmd_free(self->_vision); self->_vision = nullptr; }
        if (self->_context) { llama_free(self->_context); self->_context = nullptr; }
        if (self->_model) { llama_model_free(self->_model); self->_model = nullptr; }
        @synchronized (self) { self->_loaded = NO; }
    });
#endif
}

- (void)generateReplyForPrompt:(NSString *)prompt imageData:(NSData *)imageData completion:(void (^)(NSString *, NSError *))completion {
#if !UY_HAS_LLAMA_VISION
    NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:@"The llama.cpp multimodal framework is not linked yet. Build and link the iOS libmtmd framework first."}];
    dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
#else
    dispatch_async(_queue, ^{
        if (!self->_model || !self->_context || !self->_sampler || !self->_vision) {
            NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:6 userInfo:@{NSLocalizedDescriptionKey:@"Load Qwen3-VL before sending a message."}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }

        llama_memory_clear(llama_get_memory(self->_context), true);
        llama_sampler_reset(self->_sampler);

        NSString *mediaMarker = [NSString stringWithUTF8String:mtmd_default_marker()];
        NSString *userContent = imageData ? [NSString stringWithFormat:@"%@\n%@", mediaMarker, prompt] : prompt;
        NSString *formatted = [NSString stringWithFormat:@"<|im_start|>system\nYou are a careful engineering research assistant. Analyze only what is visible. Never invent physical dimensions from pixels. If no calibrated scale is visible, state that real-world dimensions cannot be determined. Distinguish visual estimates from verified measurements.\n<|im_end|>\n<|im_start|>user\n%@<|im_end|>\n<|im_start|>assistant\n", userContent];
        const char *input = formatted.UTF8String;
        llama_pos nPast = 0;
        int32_t evalResult = 0;

        if (imageData) {
            mtmd_helper_init_opt options = mtmd_helper_init_opt_default();
            mtmd_helper_bitmap_wrapper bitmap = mtmd_helper_bitmap_init_from_buf(self->_vision,
                (const unsigned char *)imageData.bytes, imageData.length, false, options);
            if (!bitmap.bitmap) {
                NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:7 userInfo:@{NSLocalizedDescriptionKey:@"Could not decode the selected screenshot. Use a PNG or JPEG image."}];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
                return;
            }
            mtmd_input_chunks *chunks = mtmd_input_chunks_init();
            mtmd_input_text textInput = {input, strlen(input), true, true};
            const mtmd_bitmap *bitmaps[] = {bitmap.bitmap};
            evalResult = mtmd_tokenize(self->_vision, chunks, &textInput, bitmaps, 1);
            if (evalResult == 0) {
                evalResult = mtmd_helper_eval_chunks(self->_vision, self->_context, chunks, 0, 0, 512, true, &nPast);
            }
            mtmd_input_chunks_free(chunks);
            mtmd_bitmap_free(bitmap.bitmap);
            if (bitmap.video_ctx) mtmd_helper_video_free(bitmap.video_ctx);
        } else {
            const llama_vocab *vocab = llama_model_get_vocab(self->_model);
            int32_t capacity = (int32_t)MAX(512, strlen(input) + 32);
            std::vector<llama_token> tokens((size_t)capacity);
            int32_t tokenCount = llama_tokenize(vocab, input, (int32_t)strlen(input), tokens.data(), capacity, true, true);
            if (tokenCount < 0) {
                tokens.resize((size_t)(-tokenCount));
                tokenCount = llama_tokenize(vocab, input, (int32_t)strlen(input), tokens.data(), (int32_t)tokens.size(), true, true);
            }
            if (tokenCount <= 0) evalResult = 1;
            else {
                tokens.resize((size_t)tokenCount);
                llama_batch batch = llama_batch_get_one(tokens.data(), (int32_t)tokens.size());
                evalResult = llama_decode(self->_context, batch);
                nPast = tokenCount;
            }
        }

        if (evalResult != 0) {
            NSError *error = [NSError errorWithDomain:UYQwenRuntimeErrorDomain code:8 userInfo:@{NSLocalizedDescriptionKey:@"Qwen3-VL could not process the prompt or image. Try a smaller screenshot or a shorter prompt."}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }

        const llama_vocab *vocab = llama_model_get_vocab(self->_model);
        std::string output;
        output.reserve(2048);
        char piece[512];
        for (int i = 0; i < 384; ++i) {
            llama_token token = llama_sampler_sample(self->_sampler, self->_context, -1);
            llama_sampler_accept(self->_sampler, token);
            if (llama_vocab_is_eog(vocab, token)) break;
            int pieceLength = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, true);
            if (pieceLength > 0) output.append(piece, (size_t)pieceLength);
            llama_batch nextBatch = llama_batch_get_one(&token, 1);
            if (llama_decode(self->_context, nextBatch) != 0) break;
            nPast++;
        }
        NSString *reply = [[NSString alloc] initWithBytes:output.data() length:output.size() encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(reply ?: @"", nil); });
    });
#endif
}

@end
