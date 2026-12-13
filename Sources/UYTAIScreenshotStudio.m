#import "UYTAIScreenshotStudio.h"
#import "UYTAIQwenModelController.h"
#import "UYTAIQwenChatController.h"

@interface UYTAIScreenshotStudioController ()
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *projects;
@property (nonatomic, copy) NSString *rootPath;
@end

@implementation UYTAIScreenshotStudioController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AI Screenshot Studio";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(createProject)];
    self.navigationItem.leftBarButtonItem = self.editButtonItem;
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    self.rootPath = [documents stringByAppendingPathComponent:@"AIScreenshotStudio"];
    [[NSFileManager defaultManager] createDirectoryAtPath:self.rootPath withIntermediateDirectories:YES attributes:nil error:nil];
    [self loadProjects];
    if (self.projects.count == 0) [self showWelcome];
}

- (NSString *)indexPathOnDisk {
    return [self.rootPath stringByAppendingPathComponent:@"projects.plist"];
}

- (void)loadProjects {
    NSArray *saved = [NSArray arrayWithContentsOfFile:[self indexPathOnDisk]];
    self.projects = [NSMutableArray array];
    for (NSDictionary *item in saved) {
        if ([item isKindOfClass:[NSDictionary class]] && [item[@"id"] isKindOfClass:[NSString class]]) {
            [self.projects addObject:[item mutableCopy]];
        }
    }
}

- (void)saveProjects {
    [self.projects writeToFile:[self indexPathOnDisk] atomically:YES];
}

- (void)showWelcome {
    self.tableView.backgroundView = nil;
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor secondaryLabelColor];
    label.text = @"Create a project to collect video screenshots and research notes.\n\nScreenshots are saved inside the app. You can export them with the Share button.";
    label.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *container = [[UIView alloc] initWithFrame:self.tableView.bounds];
    [container addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:28],
        [label.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-28],
        [label.centerYAnchor constraintEqualToAnchor:container.centerYAnchor]
    ]];
    self.tableView.backgroundView = container;
}

- (void)createProject {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"New Project" message:@"Give this research project a name." preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Project name";
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!name.length) return;
        NSString *identifier = NSUUID.UUID.UUIDString;
        NSMutableDictionary *project = [@{@"id": identifier, @"name": name, @"created": [NSDate date], @"screenshots": @[]} mutableCopy];
        [weakSelf.projects insertObject:project atIndex:0];
        NSString *directory = [weakSelf.rootPath stringByAppendingPathComponent:identifier];
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
        [weakSelf saveProjects];
        [weakSelf.tableView reloadData];
        [weakSelf showProjectActions:project];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showProjectActions:(NSMutableDictionary *)project {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:project[@"name"] message:@"Project workspace" preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Capture YouTube Screen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self captureScreenForProject:project];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Analyze Project Screenshot" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self chooseScreenshotForAnalysis:project];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Qwen Local Model" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UYTAIQwenModelController *modelController = [[UYTAIQwenModelController alloc] init];
        [self.navigationController pushViewController:modelController animated:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Export Screenshots" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self exportProject:project];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)chooseScreenshotForAnalysis:(NSDictionary *)project {
    NSArray *items = project[@"screenshots"];
    if (!items.count) { [self showMessage:@"Capture a YouTube screenshot in this project first."]; return; }
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:@"Choose Screenshot" message:@"Select a saved project image to analyze locally." preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *item in [items reverseObjectEnumerator]) {
        NSString *filename = item[@"file"];
        NSString *title = filename.lastPathComponent ?: @"Screenshot";
        [picker addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *directory = [self.rootPath stringByAppendingPathComponent:project[@"id"]];
            NSString *path = [directory stringByAppendingPathComponent:filename];
            NSData *imageData = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
            if (!imageData.length) { [self showMessage:@"The selected screenshot could not be read."]; return; }
            UYTAIQwenChatController *chat = [[UYTAIQwenChatController alloc] initWithImageData:imageData];
            [self.navigationController pushViewController:chat animated:YES];
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (picker.popoverPresentationController) picker.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)captureScreenForProject:(NSMutableDictionary *)project {
    UIWindow *window = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
            if (candidate.isKeyWindow) { window = candidate; break; }
        }
        if (window) break;
    }
    if (!window) {
        [self showMessage:@"No active app window was found."];
        return;
    }
    CGSize size = window.bounds.size;
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    BOOL rendered = [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!rendered || !image) {
        [self showMessage:@"The screen could not be captured. Some protected video surfaces may not be capturable."];
        return;
    }
    NSData *png = UIImagePNGRepresentation(image);
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSString *filename = [NSString stringWithFormat:@"%@.png", identifier];
    NSString *directory = [self.rootPath stringByAppendingPathComponent:project[@"id"]];
    NSString *path = [directory stringByAppendingPathComponent:filename];
    NSError *error = nil;
    if (![png writeToFile:path options:NSDataWritingAtomic error:&error]) {
        [self showMessage:error.localizedDescription ?: @"Could not save screenshot."];
        return;
    }
    NSMutableArray *items = [project[@"screenshots"] mutableCopy] ?: [NSMutableArray array];
    [items addObject:@{@"file": filename, @"captured": [NSDate date]}];
    project[@"screenshots"] = items;
    [self saveProjects];
    [self.tableView reloadData];
    [self showMessage:@"Screenshot saved to this project."];
}

- (void)exportProject:(NSDictionary *)project {
    NSArray *items = project[@"screenshots"];
    if (!items.count) { [self showMessage:@"This project has no screenshots yet."]; return; }
    NSString *directory = [self.rootPath stringByAppendingPathComponent:project[@"id"]];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSDictionary *item in items) {
        NSString *path = [directory stringByAppendingPathComponent:item[@"file"]];
        if ([[NSFileManager defaultManager] fileExistsAtPath:path]) [urls addObject:[NSURL fileURLWithPath:path]];
    }
    if (!urls.count) { [self showMessage:@"No screenshot files were found to export."]; return; }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:urls applicationActivities:nil];
    if (share.popoverPresentationController) share.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:share animated:YES completion:nil];
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"AI Screenshot Studio" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.projects.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"AIStudioProjectCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    NSDictionary *project = self.projects[indexPath.row];
    cell.textLabel.text = project[@"name"];
    NSUInteger count = [project[@"screenshots"] count];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu screenshot%@", (unsigned long)count, count == 1 ? @"" : @"s"];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self showProjectActions:self.projects[indexPath.row]];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSDictionary *project = self.projects[indexPath.row];
    NSString *directory = [self.rootPath stringByAppendingPathComponent:project[@"id"]];
    [[NSFileManager defaultManager] removeItemAtPath:directory error:nil];
    [self.projects removeObjectAtIndex:indexPath.row];
    [self saveProjects];
    [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    if (self.projects.count == 0) [self showWelcome];
}

@end
