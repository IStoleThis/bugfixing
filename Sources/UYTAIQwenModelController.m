#import "UYTAIQwenModelController.h"\n#import "UYTAIQwenChatController.h"\n#import "UYTAIQwenRuntime.h"
#import <CommonCrypto/CommonDigest.h>

static NSString * const UYQwenModelFilename = @"Qwen3-1.7B-Q4_K_M.gguf";
static NSString * const UYQwenModelURL = @"https://huggingface.co/ggml-org/Qwen3-1.7B-GGUF/resolve/daeb8e2d528a760970442092f6bf1e55c3b659eb/Qwen3-1.7B-Q4_K_M.gguf";
static NSString * const UYQwenExpectedSHA256 = @"d2387ca2dbfee2ffabce7120d3770dadca0b293052bc2f0e138fdc940d9bc7b5";

@interface UYTAIQwenModelController () <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, strong) UIButton *deleteButton;\n@property (nonatomic, strong) UIButton *chatButton;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDownloadTask *downloadTask;
@property (nonatomic, copy) NSString *modelPath;
@property (nonatomic, assign) int64_t expectedBytes;
@end

@implementation UYTAIQwenModelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Qwen Local Model";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [support stringByAppendingPathComponent:@"AIScreenshotStudio/Models"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    self.modelPath = [directory stringByAppendingPathComponent:UYQwenModelFilename];
    self.expectedBytes = 1280000000;

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    self.statusLabel.numberOfLines = 0;
    self.detailLabel = [[UILabel alloc] init];
    self.detailLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.detailLabel.textColor = UIColor.secondaryLabelColor;
    self.detailLabel.numberOfLines = 0;
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.downloadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.downloadButton setTitle:@"Download Qwen (about 1.28 GB)" forState:UIControlStateNormal];
    [self.downloadButton addTarget:self action:@selector(startDownload) forControlEvents:UIControlEventTouchUpInside];
    self.chatButton = [UIButton buttonWithType:UIButtonTypeSystem];\n    [self.chatButton setTitle:@"Open Local Qwen Chat" forState:UIControlStateNormal];\n    [self.chatButton addTarget:self action:@selector(openChat) forControlEvents:UIControlEventTouchUpInside];\n    self.deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.deleteButton setTitle:@"Delete Local Model" forState:UIControlStateNormal];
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

- (void)refreshState {
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:self.modelPath];
    if (exists) {
        NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:self.modelPath error:nil];
        unsigned long long bytes = [attributes[NSFileSize] unsignedLongLongValue];
        self.statusLabel.text = @"Qwen model downloaded";
        self.detailLabel.text = [NSString stringWithFormat:@"Stored locally in the app sandbox (%0.2f GB).\n\nThe model is not sent to a server for inference. The llama.cpp iOS/Metal runtime still needs to be linked into the tweak before chat or model loading can be enabled.", bytes / 1000000000.0];
        self.downloadButton.enabled = NO;
        self.deleteButton.enabled = YES;
    } else {
        self.statusLabel.text = self.downloadTask ? @"Downloading Qwen…" : @"Qwen model not installed";
        self.detailLabel.text = @"Qwen3 1.7B Instruct · GGUF · Q4_K_M · Apache 2.0\n\nDownload is approximately 1.28 GB. Network is used only to fetch the model file; this screen does not send prompts or perform cloud inference.";
        self.downloadButton.enabled = self.downloadTask == nil;
        self.deleteButton.enabled = NO;
    }
}

- (void)startDownload {
    if (self.downloadTask) return;
    NSURL *url = [NSURL URLWithString:UYQwenModelURL];
    if (!url) return;
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.allowsCellularAccess = YES;
    self.session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:nil];
    self.downloadTask = [self.session downloadTaskWithURL:url];
    self.progressView.progress = 0;
    self.statusLabel.text = @"Starting download…";
    self.detailLabel.text = @"Keep the app open while the model downloads. The file is roughly 1.28 GB.";
    self.downloadButton.enabled = NO;
    [self.downloadTask resume];
}

- (void)openChat {\n    UYTAIQwenChatController *chat = [[UYTAIQwenChatController alloc] init];\n    [self.navigationController pushViewController:chat animated:YES];\n}\n\n- (void)deleteModel {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Delete Qwen model?" message:@"This removes the downloaded model file from this app. You can download it again later." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[NSFileManager defaultManager] removeItemAtPath:self.modelPath error:nil];
        [self refreshState];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    int64_t total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : self.expectedBytes;
    float progress = total > 0 ? (float)totalBytesWritten / (float)total : 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.progressView.progress = MIN(1.0, MAX(0.0, progress));
        self.statusLabel.text = [NSString stringWithFormat:@"Downloading Qwen… %0.0f%%", progress * 100.0];
        self.detailLabel.text = [NSString stringWithFormat:@"%0.0f MB of about 1,280 MB", totalBytesWritten / 1000000.0];
    });
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didFinishDownloadingToURL:(NSURL *)location {
    NSError *moveError = nil;
    [[NSFileManager defaultManager] removeItemAtPath:self.modelPath error:nil];
    if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:self.modelPath] error:&moveError]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.downloadTask = nil;
            self.statusLabel.text = @"Download could not be saved";
            self.detailLabel.text = moveError.localizedDescription ?: @"Check available device storage and try again.";
            self.downloadButton.enabled = YES;
        });
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSData *file = [NSData dataWithContentsOfFile:self.modelPath options:NSDataReadingMappedIfSafe error:nil];
        unsigned char digest[CC_SHA256_DIGEST_LENGTH] = {0};
        if (file) CC_SHA256(file.bytes, (CC_LONG)file.length, digest);
        NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
        for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
        BOOL valid = file.length > 0 && [hex isEqualToString:UYQwenExpectedSHA256];
        if (!valid) [[NSFileManager defaultManager] removeItemAtPath:self.modelPath error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.downloadTask = nil;
            [self.session finishTasksAndInvalidate];
            self.session = nil;
            self.progressView.progress = valid ? 1.0 : 0.0;
            self.statusLabel.text = valid ? @"Qwen downloaded and verified" : @"Model verification failed";
            self.detailLabel.text = valid
                ? @"The Q4_K_M model is saved locally. Inference is not active yet: this tweak still needs the llama.cpp iOS/Metal library integrated and device-tested."
                : @"The downloaded file did not match the published SHA-256 checksum and was deleted. Please retry.";
            self.downloadButton.enabled = !valid;
            self.deleteButton.enabled = valid;\n            self.chatButton.enabled = valid;
        });
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloadTask = nil;
        self.session = nil;
        self.statusLabel.text = @"Download failed";
        self.detailLabel.text = error.localizedDescription ?: @"An unknown network error occurred.";
        self.downloadButton.enabled = YES;
    });
}

@end
