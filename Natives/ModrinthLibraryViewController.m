#import "ModrinthLibraryViewController.h"
#import "LauncherMenuViewController.h"
#import "PLProfiles.h"
#import "utils.h"
#import "installer/ModpackInstallViewController.h"

static NSString * const kModdedProfileName = @"ZENITH NEXUS • Modded";
static NSString * const kModdedRelativeDirectory = @"./custom_gamedir/ZenithNexus-Modded";

@interface ModrinthLibraryViewController () <UISearchResultsUpdating>
@property(nonatomic) UISearchController *searchController;
@property(nonatomic) UISegmentedControl *typeControl;
@property(nonatomic) UITextField *versionField;
@property(nonatomic) UISegmentedControl *loaderControl;
@property(nonatomic) NSArray<NSDictionary *> *projects;
@property(nonatomic) UIActivityIndicatorView *spinner;
@property(nonatomic) NSString *activeType;
@property(nonatomic) NSUInteger searchGeneration;
@end

@implementation ModrinthLibraryViewController

- (id)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"Modrinth Library";
    return self;
}

- (NSString *)imageName { return @"square.grid.2x2"; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.tableView.rowHeight = 86;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Modded profile" style:UIBarButtonItemStylePlain target:self action:@selector(showProfileInfo)];

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = self.searchController;
    self.definesPresentationContext = YES;

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 144)];
    self.typeControl = [[UISegmentedControl alloc] initWithItems:@[@"Mods", @"Modpacks", @"Packs", @"Shaders", @"Data"]];
    self.typeControl.frame = CGRectMake(12, 10, header.bounds.size.width - 24, 34);
    self.typeControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.typeControl.selectedSegmentIndex = 0;
    [self.typeControl addTarget:self action:@selector(typeChanged) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.typeControl];

    self.loaderControl = [[UISegmentedControl alloc] initWithItems:@[@"All", @"Fabric", @"Forge", @"NeoForge", @"Quilt"]];
    self.loaderControl.frame = CGRectMake(12, 52, header.bounds.size.width - 24, 32);
    self.loaderControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.loaderControl.selectedSegmentIndex = 0;
    [self.loaderControl addTarget:self action:@selector(searchProjects) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.loaderControl];

    self.versionField = [[UITextField alloc] initWithFrame:CGRectMake(12, 94, header.bounds.size.width - 24, 38)];
    self.versionField.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.versionField.placeholder = @"Minecraft version (e.g. 1.21.1)";
    self.versionField.borderStyle = UITextBorderStyleRoundedRect;
    [self.versionField addTarget:self action:@selector(searchProjects) forControlEvents:UIControlEventEditingDidEndOnExit];
    self.versionField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.versionField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [header addSubview:self.versionField];
    self.tableView.tableHeaderView = header;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:self.spinner];
    self.projects = @[];
    [self ensureModdedProfile];
    [self searchProjects];
}

- (NSString *)projectType {
    return @[@"mod", @"modpack", @"resourcepack", @"shader", @"datapack"][MAX(0, self.typeControl.selectedSegmentIndex)];
}

- (NSString *)targetFolderForType:(NSString *)type {
    if ([type isEqualToString:@"mod"]) return @"mods";
    if ([type isEqualToString:@"resourcepack"]) return @"resourcepacks";
    if ([type isEqualToString:@"shader"]) return @"shaderpacks";
    if ([type isEqualToString:@"datapack"]) return @"datapacks";
    return @"modrinth-imports";
}

- (NSString *)moddedGameDirectory {
    NSString *root = [NSString stringWithUTF8String:getenv("POJAV_GAME_DIR") ?: ""];
    return [[root stringByAppendingPathComponent:@"custom_gamedir/ZenithNexus-Modded"] stringByStandardizingPath];
}

- (void)ensureModdedProfile {
    NSMutableDictionary *profiles = PLProfiles.current.profiles;
    if (!profiles[kModdedProfileName]) {
        profiles[kModdedProfileName] = [@{
            @"name": kModdedProfileName,
            @"lastVersionId": @"latest-release",
            @"gameDir": kModdedRelativeDirectory
        } mutableCopy];
        [PLProfiles.current save];
    }
    NSString *directory = [self moddedGameDirectory];
    for (NSString *folder in @[@"mods", @"resourcepacks", @"shaderpacks", @"datapacks", @"modrinth-imports"]) {
        [NSFileManager.defaultManager createDirectoryAtPath:[directory stringByAppendingPathComponent:folder] withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

- (void)showProfileInfo {
    NSString *message = [NSString stringWithFormat:@"Modrinth downloads are stored in:\n%@\n\nSelect “%@” in Profiles to launch this separate game directory. Your Vanilla directory is not modified.", [self moddedGameDirectory], kModdedProfileName];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Dedicated Modded profile" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)typeChanged {
    if ([self.projectType isEqualToString:@"modpack"]) {
        ModpackInstallViewController *vc = [ModpackInstallViewController new];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        [self presentViewController:nav animated:YES completion:nil];
        return;
    }
    [self searchProjects];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(searchProjects) object:nil];
    [self performSelector:@selector(searchProjects) withObject:nil afterDelay:0.45];
}

- (void)searchProjects {
    NSUInteger generation = ++self.searchGeneration;
    [self.spinner startAnimating];
    NSString *query = self.searchController.searchBar.text ?: @"";
    NSString *version = self.versionField.text ?: @"";
    NSString *type = self.projectType;
    NSMutableArray *facets = [NSMutableArray arrayWithObject:@[[NSString stringWithFormat:@"project_type:%@", type]]];
    if (version.length) [facets addObject:@[[NSString stringWithFormat:@"versions:%@", version]]];
    NSInteger loaderIndex = self.loaderControl.selectedSegmentIndex;
    if (loaderIndex > 0 && [type isEqualToString:@"mod"]) {
        NSString *loader = @[@"", @"fabric", @"forge", @"neoforge", @"quilt"][loaderIndex];
        [facets addObject:@[[NSString stringWithFormat:@"categories:%@", loader]]];
    }
    NSDictionary *params = @{@"query": query, @"limit": @30, @"index": @"relevance", @"facets": [NSJSONSerialization dataWithJSONObject:facets options:0 error:nil]};
    NSString *facetString = [[NSString alloc] initWithData:params[@"facets"] encoding:NSUTF8StringEncoding];
    NSURLComponents *components = [NSURLComponents componentsWithString:@"https://api.modrinth.com/v2/search"];
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"query" value:query],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"30"],
        [NSURLQueryItem queryItemWithName:@"index" value:@"relevance"],
        [NSURLQueryItem queryItemWithName:@"facets" value:facetString]
    ];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    [request setValue:@"ZenithNexus/1.0 (iOS launcher)" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *hits = [json[@"hits"] isKindOfClass:NSArray.class] ? json[@"hits"] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.searchGeneration) return;
            [self.spinner stopAnimating];
            if (error || !hits) {
                self.projects = @[];
                [self.tableView reloadData];
                return;
            }
            self.projects = hits;
            [self.tableView reloadData];
        });
    }];
    [task resume];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.projects.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ModrinthProject"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ModrinthProject"];
    NSDictionary *project = self.projects[indexPath.row];
    cell.textLabel.text = project[@"title"] ?: @"Untitled project";
    cell.detailTextLabel.text = project[@"description"] ?: @"Modrinth project";
    cell.detailTextLabel.numberOfLines = 2;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.imageView.image = [UIImage systemImageNamed:@"shippingbox"];
    cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
    cell.imageView.clipsToBounds = YES;
    NSString *icon = project[@"icon_url"];
    if (icon.length) {
        NSURL *url = [NSURL URLWithString:icon];
        [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (!data || error) return;
            UIImage *image = [UIImage imageWithData:data];
            dispatch_async(dispatch_get_main_queue(), ^{
                UITableViewCell *visible = [tableView cellForRowAtIndexPath:indexPath];
                if (visible && [self.projects[indexPath.row][@"project_id"] isEqual:project[@"project_id"]]) visible.imageView.image = image;
            });
        }] resume];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *project = self.projects[indexPath.row];
    NSString *projectID = project[@"project_id"];
    [self.spinner startAnimating];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.modrinth.com/v2/project/%@/version", projectID]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"ZenithNexus/1.0 (iOS launcher)" forHTTPHeaderField:@"User-Agent"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSArray *versions = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *wantedVersion = self.versionField.text;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            NSMutableArray *actions = [NSMutableArray array];
            for (NSDictionary *version in versions) {
                NSArray *gameVersions = version[@"game_versions"];
                NSArray *loaders = version[@"loaders"] ?: @[];
                if (wantedVersion.length && ![gameVersions containsObject:wantedVersion]) continue;
                NSInteger selectedLoader = self.loaderControl.selectedSegmentIndex;
                if (selectedLoader > 0 && ![loaders containsObject:@[@"", @"fabric", @"forge", @"neoforge", @"quilt"][selectedLoader]]) continue;
                NSDictionary *file = nil;
                for (NSDictionary *candidate in version[@"files"]) if ([candidate[@"primary"] boolValue]) { file = candidate; break; }
                if (!file) file = [version[@"files"] firstObject];
                if (!file[@"url"]) continue;
                NSString *label = [NSString stringWithFormat:@"%@ • %@", version[@"name"] ?: version[@"version_number"], [gameVersions componentsJoinedByString:@", "]];
                [actions addObject:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    [self downloadFile:file project:project type:self.projectType];
                }]];
                if (actions.count >= 8) break;
            }
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:project[@"title"] message:project[@"description"] preferredStyle:UIAlertControllerStyleActionSheet];
            for (UIAlertAction *action in actions) [sheet addAction:action];
            [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            if (!actions.count) {
                sheet.message = @"No compatible versions were returned. Check the Minecraft version filter.";
            }
            sheet.popoverPresentationController.sourceView = self.view;
            sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:indexPath];
            [self presentViewController:sheet animated:YES completion:nil];
        });
    }] resume];
}

- (void)downloadFile:(NSDictionary *)file project:(NSDictionary *)project type:(NSString *)type {
    NSString *urlString = file[@"url"];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    NSString *folderName = [self targetFolderForType:type];
    NSString *targetFolder = [[self moddedGameDirectory] stringByAppendingPathComponent:folderName];
    [NSFileManager.defaultManager createDirectoryAtPath:targetFolder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *filename = file[@"filename"] ?: url.lastPathComponent;
    NSString *destination = [targetFolder stringByAppendingPathComponent:filename.lastPathComponent];
    [self.spinner startAnimating];
    NSURLSessionDownloadTask *task = [NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSError *moveError = nil;
        if (!error && location) {
            [NSFileManager.defaultManager removeItemAtPath:destination error:nil];
            [NSFileManager.defaultManager moveItemAtURL:location toURL:[NSURL fileURLWithPath:destination] error:&moveError];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            NSString *message = error ? error.localizedDescription : (moveError ? moveError.localizedDescription : [NSString stringWithFormat:@"Installed %@ into the Modded profile. Select “%@” in Profiles to use it.", filename, kModdedProfileName]);
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:(error || moveError) ? @"Download failed" : @"Installed" message:message preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:alert animated:YES completion:nil];
        });
    }];
    [task resume];
}

@end
