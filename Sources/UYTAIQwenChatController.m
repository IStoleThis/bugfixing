#import "UYTAIQwenChatController.h"
#import "UYTAIQwenRuntime.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface UYTAIQwenChatController () <UITextViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITextView *transcriptView;
@property (nonatomic, strong) UITextView *composerView;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) UIButton *imageButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, copy) NSString *modelPath;
@property (nonatomic, copy) NSString *projectorPath;
@property (nonatomic, strong) NSMutableString *transcript;
@property (nonatomic, strong) NSData *selectedImageData;
@end

@implementation UYTAIQwenChatController

- (instancetype)initWithImageData:(NSData *)imageData {
    self = [super init];
    if (self) _selectedImageData = imageData;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Qwen3-VL Local Chat";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.transcript = [NSMutableString string];
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [support stringByAppendingPathComponent:@"AIScreenshotStudio/Models"];
    self.modelPath = [directory stringByAppendingPathComponent:@"Qwen3VL-2B-Instruct-Q4_K_M.gguf"];
    self.projectorPath = [directory stringByAppendingPathComponent:@"mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf"];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.text = self.selectedImageData ? @"Project screenshot attached · local image analysis" : ([UYTAIQwenRuntime sharedRuntime].isLoaded ? @"Qwen3-VL loaded · local vision and text" : @"Qwen3-VL is not loaded");
    self.transcriptView = [[UITextView alloc] init];
    self.transcriptView.editable = NO;
    self.transcriptView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.transcriptView.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.transcriptView.layer.cornerRadius = 10;
    self.composerView = [[UITextView alloc] init];
    self.composerView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.composerView.layer.borderWidth = 1;
    self.composerView.layer.borderColor = UIColor.separatorColor.CGColor;
    self.composerView.layer.cornerRadius = 9;
    self.composerView.text = @"Ask about the screenshot or component…";
    self.composerView.delegate = self;
    self.imageButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.imageButton setTitle:@"Attach Screenshot" forState:UIControlStateNormal];
    [self.imageButton addTarget:self action:@selector(chooseScreenshot) forControlEvents:UIControlEventTouchUpInside];
    self.sendButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.sendButton setTitle:@"Send" forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendMessage) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, self.transcriptView, self.composerView, self.imageButton, self.sendButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-14],
        [stack.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [self.transcriptView.heightAnchor constraintGreaterThanOrEqualToConstant:160],
        [self.composerView.heightAnchor constraintEqualToConstant:86],
        [self.imageButton.heightAnchor constraintEqualToConstant:34],
        [self.sendButton.heightAnchor constraintEqualToConstant:42]
    ]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Unload" style:UIBarButtonItemStylePlain target:self action:@selector(unloadModel)];
    if (![UYTAIQwenRuntime sharedRuntime].isLoaded) [self loadModel];
}

- (void)textViewDidBeginEditing:(UITextView *)textView {
    if (textView == self.composerView && [textView.text isEqualToString:@"Ask about the screenshot or component…"]) textView.text = @"";
}

- (void)textViewDidEndEditing:(UITextView *)textView {
    if (textView == self.composerView && textView.text.length == 0) textView.text = @"Ask about the screenshot or component…";
}

- (void)chooseScreenshot {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypePNG, UTTypeJPEG] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *error = nil;
    self.selectedImageData = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&error];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (self.selectedImageData.length == 0) {
        self.statusLabel.text = error.localizedDescription ?: @"Could not read screenshot";
        return;
    }
    self.statusLabel.text = [NSString stringWithFormat:@"Screenshot attached (%0.1f MB) · processed on-device", self.selectedImageData.length / 1000000.0];
}

- (void)loadModel {
    self.statusLabel.text = @"Loading Qwen3-VL and vision encoder locally…";
    self.sendButton.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL loaded = [[UYTAIQwenRuntime sharedRuntime] loadModelAtPath:self.modelPath visionProjectorPath:self.projectorPath error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.statusLabel.text = loaded ? @"Qwen3-VL loaded · image and text inference stay on this device" : (error.localizedDescription ?: @"Could not load Qwen3-VL");
            self.sendButton.enabled = loaded;
        });
    });
}

- (void)unloadModel {
    [[UYTAIQwenRuntime sharedRuntime] unloadModel];
    self.statusLabel.text = @"Qwen3-VL unloaded to free memory";
    self.sendButton.enabled = NO;
}

- (void)sendMessage {
    NSString *prompt = [self.composerView.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!prompt.length || [prompt isEqualToString:@"Ask about the screenshot or component…"]) {
        prompt = self.selectedImageData ? @"Describe this screenshot and identify visible engineering features. Do not estimate real-world dimensions without a scale reference." : @"";
    }
    if (!prompt.length) return;
    self.sendButton.enabled = NO;
    NSString *attachment = self.selectedImageData ? @" [screenshot attached]" : @"";
    [self.transcript appendFormat:@"You%@ : %@\n\nQwen3-VL: ", attachment, prompt];
    self.transcriptView.text = self.transcript;
    self.composerView.text = @"";
    NSData *imageData = self.selectedImageData;
    self.selectedImageData = nil;
    [UYTAIQwenRuntime.sharedRuntime generateReplyForPrompt:prompt imageData:imageData completion:^(NSString *reply, NSError *error) {
        if (error) [self.transcript appendFormat:@"Error: %@\n\n", error.localizedDescription];
        else [self.transcript appendFormat:@"%@\n\n", reply ?: @""];
        self.transcriptView.text = self.transcript;
        [self.transcriptView scrollRangeToVisible:NSMakeRange(self.transcriptView.text.length, 0)];
        self.sendButton.enabled = [UYTAIQwenRuntime sharedRuntime].isLoaded;
        self.statusLabel.text = [UYTAIQwenRuntime sharedRuntime].isLoaded ? @"Qwen3-VL ready · local inference" : @"Qwen3-VL unloaded";
    }];
}

@end
