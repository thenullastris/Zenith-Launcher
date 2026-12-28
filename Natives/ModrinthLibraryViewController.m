#import "ModrinthLibraryViewController.h"
#import "LauncherMenuViewController.h"
#import "ModrinthInstalledViewController.h"
#import "ModrinthManager.h"
#import "ModrinthProjectViewController.h"
#import "UIKit+AFNetworking.h"
#import "ZNTheme.h"
#import "installer/ModpackInstallViewController.h"

@interface ModrinthLibraryViewController () <UISearchResultsUpdating>
@property(nonatomic) UISearchController *searchController;
@property(nonatomic) UISegmentedControl *typeControl;
@property(nonatomic) UITextField *versionField;
@property(nonatomic) UISegmentedControl *loaderControl;
@property(nonatomic) NSArray<NSDictionary *> *projects;
@property(nonatomic) UIActivityIndicatorView *spinner;
@property(nonatomic) NSString *activeType;
@property(nonatomic) NSUInteger searchGeneration;
@property(nonatomic) NSInteger lastTypeIndex;
@property(nonatomic) NSString *searchError;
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
    self.tableView.backgroundView = [[ZNGradientView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 86;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"Installed" style:UIBarButtonItemStylePlain target:self action:@selector(showInstalled)],
        [[UIBarButtonItem alloc] initWithTitle:@"Setup" style:UIBarButtonItemStylePlain target:self action:@selector(showSetup)]
    ];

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
    [ModrinthManager ensureProfile];
    [self applyProfileFilters];
    [self searchProjects];
}

// Start with the filters that match what the Modded profile can run
- (void)applyProfileFilters {
    self.versionField.text = ModrinthManager.gameVersion ?: @"";
    NSUInteger index = ModrinthManager.loader ? [@[@"fabric", @"forge", @"neoforge", @"quilt"] indexOfObject:ModrinthManager.loader] : NSNotFound;
    self.loaderControl.selectedSegmentIndex = index == NSNotFound ? 0 : index + 1;
}

- (NSString *)projectType {
    return @[@"mod", @"modpack", @"resourcepack", @"shader", @"datapack"][MAX(0, self.typeControl.selectedSegmentIndex)];
}

- (void)showInstalled {
    [self.navigationController pushViewController:[ModrinthInstalledViewController new] animated:YES];
}

- (void)showSetup {
    NSString *current = ModrinthManager.loader ? [NSString stringWithFormat:@"Current: %@ for Minecraft %@.", ModrinthManager.loader, ModrinthManager.gameVersion ?: @"?"] : @"No mod loader yet, so mods will not load.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Modded profile" message:[current stringByAppendingString:@"\nEnter a Minecraft version, then pick a loader."] preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"e.g. 1.21.1";
        field.text = ModrinthManager.gameVersion;
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    }];
    for (NSString *loader in @[@"Fabric", @"Quilt"]) {
        [alert addAction:[UIAlertAction actionWithTitle:[@"Install " stringByAppendingString:loader] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *version = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (version.length) [self installLoader:loader.lowercaseString version:version];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)installLoader:(NSString *)loader version:(NSString *)version {
    [self.spinner startAnimating];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        BOOL installed = [ModrinthManager installLoader:loader gameVersion:version error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            if (installed) {
                if ([self.navigationController respondsToSelector:@selector(reloadProfileList)]) {
                    [self.navigationController performSelector:@selector(reloadProfileList)];
                }
                [self applyProfileFilters];
                [self searchProjects];
            }
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:installed ? @"Ready" : @"Setup failed" message:installed ? @"The Modded profile is set up and selected." : error preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:alert animated:YES completion:nil];
        });
    });
}

- (void)typeChanged {
    if ([self.projectType isEqualToString:@"modpack"]) {
        // Modpacks create their own profile through the launcher's installer
        self.typeControl.selectedSegmentIndex = self.lastTypeIndex;
        ModpackInstallViewController *vc = [ModpackInstallViewController new];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        [self presentViewController:nav animated:YES completion:nil];
        return;
    }
    self.lastTypeIndex = self.typeControl.selectedSegmentIndex;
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
    // Data packs are listed as a category in the v2 search API
    NSString *typeFacet = [type isEqualToString:@"datapack"] ? @"categories:datapack" : [@"project_type:" stringByAppendingString:type];
    NSMutableArray *facets = [NSMutableArray arrayWithObject:@[typeFacet]];
    if (version.length) [facets addObject:@[[NSString stringWithFormat:@"versions:%@", version]]];
    NSInteger loaderIndex = self.loaderControl.selectedSegmentIndex;
    if (loaderIndex > 0 && [type isEqualToString:@"mod"]) {
        NSString *loader = @[@"", @"fabric", @"forge", @"neoforge", @"quilt"][loaderIndex];
        [facets addObject:@[[NSString stringWithFormat:@"categories:%@", loader]]];
    }
    NSString *facetString = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:facets options:0 error:nil] encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSDictionary *json = [ModrinthManager getJSON:@"search" query:@{@"query": query, @"limit": @"50", @"index": @"relevance", @"facets": facetString} error:&error];
        NSArray *hits = [json isKindOfClass:NSDictionary.class] ? json[@"hits"] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.searchGeneration) return;
            [self.spinner stopAnimating];
            self.searchError = hits ? (hits.count ? nil : @"No results. Try another search or clear a filter.") : (error ?: @"Search failed.");
            self.projects = hits ?: @[];
            [self.tableView reloadData];
        });
    });
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return self.searchError; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.projects.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ModrinthProject"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ModrinthProject"];
    NSDictionary *project = self.projects[indexPath.row];
    cell.textLabel.text = project[@"title"] ?: @"Untitled project";
    cell.detailTextLabel.text = project[@"description"] ?: @"Modrinth project";
    cell.detailTextLabel.numberOfLines = 2;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
    cell.imageView.clipsToBounds = YES;
    NSString *icon = [project[@"icon_url"] isKindOfClass:NSString.class] ? project[@"icon_url"] : @"";
    [cell.imageView setImageWithURL:[NSURL URLWithString:icon] placeholderImage:[UIImage imageNamed:@"DefaultProfile"]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *project = self.projects[indexPath.row];
    ModrinthProjectViewController *vc = [[ModrinthProjectViewController alloc] initWithProjectID:project[@"project_id"] type:self.projectType title:project[@"title"]];
    [self.navigationController pushViewController:vc animated:YES];
}

@end
