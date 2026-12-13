#import "UYTAIQwenModelController.h"
#import "UYTAIQwenChatController.h"
#import "UYTAIQwenRuntime.h"
#import <CommonCrypto/CommonDigest.h>

static NSString * const UYQwenModelFilename = @"Qwen3VL-2B-Instruct-Q4_K_M.gguf";
static NSString * const UYQwenProjectorFilename = @"mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf";
static NSString * const UYQwenModelURL = @"https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/d38d39f/Qwen3VL-2B-Instruct-Q4_K_M.gguf";
static NSString * const UYQwenProjectorURL = @"https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/d38d39f/mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf";
static NSString * const UYQwenModelSHA256 = @"089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae";
static NSString * const UYQwenProjectorSHA256 = @"f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82";

@interface UYTAIQwenModelController () <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, strong) UIButton *deleteButton;
@property (nonatomic, strong) UIButton *chatButton;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDownloadTask *downloadTask;
@property (nonatomic, copy) NSString *modelPath;
@property (nonatomic, copy) NSString *projectorPath;
@property (nonatomic, assign) NSUInteger downloadIndex;
@property (nonatomic, strong) NSArray<NSDictionary *> *downloadItems;
@property (nonatomic, assign) int64_t currentExpectedBytes;
@property (nonatomic, assign) int64_t currentBytesWritten;
@end

@implementation UYTAIQwenModelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Qwen Vision Model";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [support stringByAppendingPathComponent:@"AIScreenshotStudio/Models"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    self.modelPath = [directory stringByAppendingPathComponent:UYQwenModelFilename];
    self.projectorPath = [directory stringByAppendingPathComponent:UYQwenProjectorFilename];
    self.downloadItems = @[
        @{@"url":UYQwenModelURL, @"path":self.modelPath, @"sha":UYQwenModelSHA256, @"name":@"Vision-language model", @"bytes":@(1110000000)},
        @{@"url":UYQwenProjectorURL, @"path":self.projectorPath, @"sha":UYQwenProjectorSHA256, @"name":@"Vision encoder", @"bytes":@(445000000)}
    ];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    self.statusLabel.numberOfLines = 0;
    self.detailLabel = [[UILabel alloc] init];
    self.detailLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.detailLabel.textColor = UIColor.secondaryLabelColor;
    self.detailLabel.numberOfLines = 0;
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.downloadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.downloadButton setTitle:@"Download Qwen3-VL (about 1.6 GB)" forState:UIControlStateNormal];
    [self.downloadButton addTarget:self action:@selector(startDownload) forControlEvents:UIControlEventTouchUpInside];
    self.chatButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.chatButton setTitle:@"Open Local Vision Chat" forState:UIControlStateNormal];
    [self.chatButton addTarget:self action:@selector(openChat) forControlEvents:UIControlEventTouchUpInside];
    self.deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.deleteButton setTitle:@"Delete Local Model Files" forState:UIControlStateNormal];
    [self.deleteButton setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    [self.deleteButton addTarget:self action:@selector(deleteModel) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, self.detailLabel, self.progressView, self.downloadButton, self.chatButton, self.deleteButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 18;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-22],
        [stack.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:28]
    ]];
    [self refreshState];
}

- (BOOL)modelFilesExist {
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm fileExistsAtPath:self.modelPath] && [fm fileExistsAtPath:self.projectorPath];
}

- (void)refreshState {
    BOOL modelExists = [[NSFileManager defaultManager] fileExistsAtPath:self.modelPath];
    BOOL projectorExists = [[NSFileManager defaultManager] fileExistsAtPath:self.projectorPath];
    BOOL complete = modelExists && projectorExists;
    if (complete) {
        NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:self.modelPath error:nil];
        NSDictionary *b = [[NSFileManager defaultManager] attributesOfItemAtPath:self.projectorPath error:nil];
        unsigned long long bytes = [a[NSFileSize] unsignedLongLongValue] + [b[NSFileSize] unsignedLongLongValue];
        self.statusLabel.text = @"Qwen3-VL vision model installed";
        self.detailLabel.text = [NSString stringWithFormat:@"Both model files are stored privately in this app (%0.2f GB total). Image and text inference will run locally once the llama.cpp multimodal framework is linked. This model can interpret screenshots, but physical dimensions still require a calibrated reference.", bytes / 1000000000.0];
    } else {
        self.statusLabel.text = self.downloadTask ? @"Downloading Qwen3-VL…" : @"Qwen3-VL is not fully installed";
        self.detailLabel.text = [NSString stringWithFormat:@"Qwen3-VL 2B Instruct · Q4_K_M plus Q8 vision encoder. Downloads about 1.56 GB total. You need several GB of free space for download, model loading and temporary working memory. Downloads are the only network activity; inference is designed to stay on-device.\n\nModel: %@\nVision encoder: %@", modelExists ? @"installed" : @"missing", projectorExists ? @"installed" : @"missing"];
    }
    self.downloadButton.enabled = self.downloadTask == nil && !complete;
    self.deleteButton.enabled = modelExists || projectorExists;
    self.chatButton.enabled = complete;
}

- (void)startDownload {
    if (self.downloadTask) return;
    self.downloadIndex = 0;
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.allowsCellularAccess = YES;
    self.session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:nil];
    self.progressView.progress = 0;
    self.statusLabel.text = @"Preparing Qwen3-VL download…";
    [self downloadNextFile];
}

- (void)downloadNextFile {
    if (self.downloadIndex >= self.downloadItems.count) {
        [self.session finishTasksAndInvalidate];
        self.session = nil;
        self.downloadTask = nil;
        self.progressView.progress = 1.0;
        self.statusLabel.text = @"Qwen3-VL downloaded and verified";
        [self refreshState];
        return;
    }
    NSDictionary *item = self.downloadItems[self.downloadIndex];
    self.currentExpectedBytes = [item[@"bytes"] longLongValue];
    self.currentBytesWritten = 0;
    self.statusLabel.text = [NSString stringWithFormat:@"Downloading %@ (%lu of 2)…", item[@"name"], (unsigned long)self.downloadIndex + 1];
    self.detailLabel.text = @"Keep the app open while the model files download. Each file is checked against its published SHA-256 checksum.";
    self.downloadTask = [self.session downloadTaskWithURL:[NSURL URLWithString:item[@"url"]]];
    [self.downloadTask resume];
}

- (void)openChat {
    UYTAIQwenChatController *chat = [[UYTAIQwenChatController alloc] init];
    [self.navigationController pushViewController:chat animated:YES];
}

- (void)deleteModel {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Delete Qwen3-VL files?" message:@"This unloads the local runtime and removes both model files from this app. You can download them again later." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[UYTAIQwenRuntime sharedRuntime] unloadModel];
        [[NSFileManager defaultManager] removeItemAtPath:self.modelPath error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:self.projectorPath error:nil];
        [self refreshState];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    self.currentBytesWritten = totalBytesWritten;
    int64_t expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : self.currentExpectedBytes;
    float fileProgress = expected > 0 ? (float)totalBytesWritten / (float)expected : 0;
    float overall = ((float)self.downloadIndex + MIN(1.0f, MAX(0.0f, fileProgress))) / 2.0f;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.progressView.progress = overall;
        self.statusLabel.text = [NSString stringWithFormat:@"Downloading %@… %0.0f%% overall", self.downloadItems[self.downloadIndex][@"name"], overall * 100.0];
        self.detailLabel.text = [NSString stringWithFormat:@"%0.0f MB of current file downloaded", totalBytesWritten / 1000000.0];
    });
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didFinishDownloadingToURL:(NSURL *)location {
    NSDictionary *item = self.downloadItems[self.downloadIndex];
    NSString *path = item[@"path"];
    NSError *moveError = nil;
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:path] error:&moveError]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.downloadTask = nil;
            self.statusLabel.text = @"Download could not be saved";
            self.detailLabel.text = moveError.localizedDescription ?: @"Check available storage and retry.";
            [self refreshState];
        });
        return;
    }

    NSString *expectedSHA = item[@"sha"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
        [stream open];
        CC_SHA256_CTX ctx;
        CC_SHA256_Init(&ctx);
        uint8_t buffer[1024 * 1024];
        NSInteger count = 0;
        while ((count = [stream read:buffer maxLength:sizeof(buffer)]) > 0) CC_SHA256_Update(&ctx, buffer, (CC_LONG)count);
        [stream close];
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256_Final(digest, &ctx);
        NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
        for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
        BOOL valid = count >= 0 && [hex isEqualToString:expectedSHA];
        if (!valid) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.downloadTask = nil;
            if (!valid) {
                [self.session invalidateAndCancel];
                self.session = nil;
                self.statusLabel.text = @"Model file verification failed";
                self.detailLabel.text = @"The downloaded file did not match the published SHA-256 checksum and was deleted. Retry the download.";
                [self refreshState];
                return;
            }
            self.downloadIndex++;
            [self downloadNextFile];
        });
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloadTask = nil;
        [self.session invalidateAndCancel];
        self.session = nil;
        self.statusLabel.text = @"Download failed";
        self.detailLabel.text = error.localizedDescription ?: @"An unknown network error occurred.";
        [self refreshState];
    });
}

@end
