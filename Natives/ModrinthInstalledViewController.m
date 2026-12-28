#import "ModrinthInstalledViewController.h"
#import "ModrinthManager.h"

@interface ModrinthInstalledViewController ()
@property(nonatomic) NSArray<NSDictionary *> *items;
@property(nonatomic) UIActivityIndicatorView *spinner;
@end

@implementation ModrinthInstalledViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"Installed";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:self.spinner];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)reload {
    self.items = ModrinthManager.installedItems;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.items.count ? @"Tap an item to update, disable or remove it." : @"Nothing is installed in the Modded profile.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"installed"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"installed"];
    NSDictionary *item = self.items[indexPath.row];
    BOOL enabled = [item[@"enabled"] boolValue];
    cell.textLabel.text = item[@"title"];
    cell.textLabel.textColor = enabled ? UIColor.labelColor : UIColor.secondaryLabelColor;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@ • %@", enabled ? @"" : @"Disabled • ", item[@"versionNumber"] ?: @"Added manually", item[@"path"]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.items[indexPath.row];
    BOOL enabled = [item[@"enabled"] boolValue];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:item[@"title"] message:nil preferredStyle:UIAlertControllerStyleAlert];
    if (item[@"projectID"]) {
        [alert addAction:[UIAlertAction actionWithTitle:@"Check for update" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self checkUpdate:item];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:enabled ? @"Disable" : @"Enable" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [ModrinthManager setEnabled:!enabled item:item];
        [self reload];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [ModrinthManager removeItem:item];
        [self reload];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)checkUpdate:(NSDictionary *)item {
    [self.spinner startAnimating];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSDictionary *update = [ModrinthManager updateForItem:item error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            if (!update) {
                [self showMessage:error ?: @"You have the newest compatible version."];
                return;
            }
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Update available" message:update[@"version_number"] preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Update" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [self install:update over:item];
            }]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:alert animated:YES completion:nil];
        });
    });
}

- (void)install:(NSDictionary *)version over:(NSDictionary *)item {
    [self.spinner startAnimating];
    self.tableView.allowsSelection = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSString *summary = [ModrinthManager installVersion:version project:item[@"projectID"] type:item[@"type"] world:item[@"world"] error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            self.tableView.allowsSelection = YES;
            [self reload];
            [self showMessage:summary ?: error];
        });
    });
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
