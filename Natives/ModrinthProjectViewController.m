#import "ModrinthProjectViewController.h"
#import "ModrinthManager.h"
#import "UIKit+AFNetworking.h"

@interface ModrinthProjectViewController ()
@property(nonatomic) NSString *projectID;
@property(nonatomic) NSString *type;
@property(nonatomic) NSArray<NSDictionary *> *versions;
@property(nonatomic) UIActivityIndicatorView *spinner;
@property(nonatomic) NSString *status;
@end

@implementation ModrinthProjectViewController

- (instancetype)initWithProjectID:(NSString *)projectID type:(NSString *)type title:(NSString *)title {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _projectID = projectID;
        _type = type;
        self.title = title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:self.spinner];
    self.status = @"Loading…";
    [self load];
}

- (void)load {
    [self.spinner startAnimating];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSDictionary *project = [ModrinthManager getJSON:[@"project/" stringByAppendingString:self.projectID] query:nil error:&error];
        NSArray *all = [ModrinthManager getJSON:[NSString stringWithFormat:@"project/%@/version", self.projectID] query:nil error:&error];
        NSMutableArray *compatible = [NSMutableArray array];
        for (NSDictionary *version in all) {
            if ([ModrinthManager isVersionCompatible:version type:self.type]) [compatible addObject:version];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            self.versions = compatible;
            NSString *empty = [self.type isEqualToString:@"mod"] && !ModrinthManager.loader
                ? @"The ZENITH NEXUS • Modded profile has no mod loader yet. Go back and tap Setup to install Fabric. Other Fabric profiles are not used by this library."
                : [NSString stringWithFormat:@"No version matches the Modded profile (Minecraft %@, %@).", ModrinthManager.gameVersion ?: @"any version", ModrinthManager.loader ?: @"no loader"];
            self.status = error ?: (compatible.count ? nil : empty);
            if (project) [self showHeader:project];
            [self.tableView reloadData];
        });
    });
}

- (void)showHeader:(NSDictionary *)project {
    CGFloat width = self.view.bounds.size.width;
    CGFloat y = 12;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 0)];

    NSArray *gallery = project[@"gallery"];
    if (gallery.count) {
        UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, width, 160)];
        scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        CGFloat x = 16;
        for (NSDictionary *image in gallery) {
            UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectMake(x, 0, 260, 160)];
            view.contentMode = UIViewContentModeScaleAspectFill;
            view.clipsToBounds = YES;
            view.layer.cornerRadius = 10;
            view.backgroundColor = UIColor.secondarySystemBackgroundColor;
            [view setImageWithURL:[NSURL URLWithString:image[@"url"]]];
            [scroll addSubview:view];
            x += 270;
            if (x > 16 + 270 * 8) break;
        }
        scroll.contentSize = CGSizeMake(x + 6, 160);
        [header addSubview:scroll];
        y += 172;
    }

    // The body is Markdown/HTML; show it as readable plain text
    NSString *body = project[@"body"] ?: project[@"description"] ?: @"";
    for (NSArray *rule in @[@[@"<[^>]+>", @""], @[@"!\\[[^\\]]*\\]\\([^)]*\\)", @""], @[@"\\[([^\\]]*)\\]\\([^)]*\\)", @"$1"], @[@"(?m)^#+\\s*", @""], @[@"\\n{3,}", @"\n\n"]]) {
        body = [body stringByReplacingOccurrencesOfString:rule[0] withString:rule[1] options:NSRegularExpressionSearch range:NSMakeRange(0, body.length)];
    }
    UITextView *text = [[UITextView alloc] initWithFrame:CGRectMake(12, y, width - 24, 200)];
    text.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    text.editable = NO;
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    text.backgroundColor = UIColor.clearColor;
    text.textColor = UIColor.labelColor;
    text.text = body;
    [header addSubview:text];

    header.frame = CGRectMake(0, 0, width, y + 208);
    self.tableView.tableHeaderView = header;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.versions.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"Compatible versions"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return self.status; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"version"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"version"];
    NSDictionary *version = self.versions[indexPath.row];
    cell.textLabel.text = version[@"name"] ?: version[@"version_number"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • %@ • %@", version[@"version_type"] ?: @"", [version[@"loaders"] componentsJoinedByString:@", "], [version[@"game_versions"] componentsJoinedByString:@", "]];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *version = self.versions[indexPath.row];
    NSString *changelog = [version[@"changelog"] isKindOfClass:NSString.class] ? version[@"changelog"] : @"";
    if (changelog.length > 700) changelog = [[changelog substringToIndex:700] stringByAppendingString:@"…"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:version[@"name"] message:changelog.length ? changelog : @"No changelog." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Install" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self chooseWorldAndInstall:version];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chooseWorldAndInstall:(NSDictionary *)version {
    if (![self.type isEqualToString:@"datapack"]) {
        [self install:version world:nil];
        return;
    }
    NSArray *worlds = ModrinthManager.worlds;
    if (!worlds.count) {
        [self showMessage:@"Data packs belong to a world. Create a world with the Modded profile first, then install this again." title:@"No worlds yet"];
        return;
    }
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:@"Install into which world?" message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSString *world in worlds) {
        [picker addAction:[UIAlertAction actionWithTitle:world style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self install:version world:world];
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)install:(NSDictionary *)version world:(NSString *)world {
    [self.spinner startAnimating];
    self.tableView.allowsSelection = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSString *summary = [ModrinthManager installVersion:version project:self.projectID type:self.type world:world error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            self.tableView.allowsSelection = YES;
            if (summary && [self.type isEqualToString:@"shader"]) {
                [self showMessage:[summary stringByAppendingString:@"\n\nShaders also need a shader mod such as Iris in the Modded profile."] title:@"Installed"];
            } else {
                [self showMessage:summary ?: error title:summary ? @"Installed" : @"Not installed"];
            }
        });
    });
}

- (void)showMessage:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
