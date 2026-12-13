#import "UYTAIQwenChatController.h"
#import "UYTAIQwenRuntime.h"

@interface UYTAIQwenChatController () <UITextViewDelegate>
@property (nonatomic, strong) UITextView *transcriptView;
@property (nonatomic, strong) UITextView *composerView;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, copy) NSString *modelPath;
@property (nonatomic, strong) NSMutableString *transcript;
@end

@implementation UYTAIQwenChatController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Qwen Local Chat";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.transcript = [NSMutableString string];
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    self.modelPath = [[support stringByAppendingPathComponent:@"AIScreenshotStudio/Models"] stringByAppendingPathComponent:@"Qwen3-1.7B-Q4_K_M.gguf"];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.text = [UYTAIQwenRuntime sharedRuntime].isLoaded ? @"Qwen is loaded · inference stays on this device" : @"Qwen is not loaded";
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
    self.composerView.text = @"Ask Qwen about your research…";\n    self.composerView.delegate = self;
    self.sendButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.sendButton setTitle:@"Send" forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendMessage) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, self.transcriptView, self.composerView, self.sendButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-14],
        [stack.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [self.transcriptView.heightAnchor constraintGreaterThanOrEqualToConstant:180],
        [self.composerView.heightAnchor constraintEqualToConstant:86],
        [self.sendButton.heightAnchor constraintEqualToConstant:42]
    ]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Unload" style:UIBarButtonItemStylePlain target:self action:@selector(unloadModel)];
    if (![UYTAIQwenRuntime sharedRuntime].isLoaded) [self loadModel];
}

- (void)textViewDidBeginEditing:(UITextView *)textView {\n    if (textView == self.composerView && [textView.text isEqualToString:@"Ask Qwen about your research…"]) textView.text = @"";\n}\n\n- (void)textViewDidEndEditing:(UITextView *)textView {\n    if (textView == self.composerView && textView.text.length == 0) textView.text = @"Ask Qwen about your research…";\n}\n\n- (void)loadModel {
    self.statusLabel.text = @"Loading local Qwen model…";
    self.sendButton.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL loaded = [[UYTAIQwenRuntime sharedRuntime] loadModelAtPath:self.modelPath error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.statusLabel.text = loaded ? @"Qwen is loaded · inference stays on this device" : (error.localizedDescription ?: @"Could not load Qwen");
            self.sendButton.enabled = loaded;
        });
    });
}

- (void)unloadModel {
    [[UYTAIQwenRuntime sharedRuntime] unloadModel];
    self.statusLabel.text = @"Qwen unloaded to free memory";
    self.sendButton.enabled = NO;
}

- (void)sendMessage {
    NSString *prompt = [self.composerView.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!prompt.length || [prompt isEqualToString:@"Ask Qwen about your research…"]) return;
    self.sendButton.enabled = NO;
    [self.transcript appendFormat:@"You: %@\n\nQwen: ", prompt];
    self.transcriptView.text = self.transcript;
    self.composerView.text = @"";
    [UYTAIQwenRuntime.sharedRuntime generateReplyForPrompt:prompt completion:^(NSString *reply, NSError *error) {
        if (error) [self.transcript appendFormat:@"Error: %@\n\n", error.localizedDescription];
        else [self.transcript appendFormat:@"%@\n\n", reply ?: @""];
        self.transcriptView.text = self.transcript;
        [self.transcriptView scrollRangeToVisible:NSMakeRange(self.transcriptView.text.length, 0)];
        self.sendButton.enabled = [UYTAIQwenRuntime sharedRuntime].isLoaded;
    }];
}

@end
