#include <CommonCrypto/CommonDigest.h>
#import "ModrinthManager.h"
#import "PLProfiles.h"
#import "installer/FabricUtils.h"
#import "utils.h"

NSString * const kModdedProfileName = @"ZENITH NEXUS • Modded";
static NSString * const kModdedRelativeDirectory = @"./custom_gamedir/ZenithNexus-Modded";

@implementation ModrinthManager

+ (NSString *)gameDirectory {
    NSString *root = [NSString stringWithUTF8String:(getenv("POJAV_GAME_DIR") ?: "")];
    return [[root stringByAppendingPathComponent:@"custom_gamedir/ZenithNexus-Modded"] stringByStandardizingPath];
}

+ (void)ensureProfile {
    [PLProfiles updateCurrent];
    NSMutableDictionary *profiles = PLProfiles.current.profiles;
    if (!profiles[kModdedProfileName]) {
        profiles[kModdedProfileName] = [@{
            @"name": kModdedProfileName,
            @"lastVersionId": @"latest-release",
            @"gameDir": kModdedRelativeDirectory
        } mutableCopy];
        [PLProfiles.current save];
    }
    for (NSString *folder in @[@"mods", @"resourcepacks", @"shaderpacks", @"saves"]) {
        [NSFileManager.defaultManager createDirectoryAtPath:[self.gameDirectory stringByAppendingPathComponent:folder] withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

#pragma mark - Loader

+ (NSString *)versionID {
    return PLProfiles.current.profiles[kModdedProfileName][@"lastVersionId"] ?: @"";
}

+ (NSString *)loader {
    NSString *identifier = self.versionID;
    if ([identifier hasPrefix:@"fabric-loader-"]) return @"fabric";
    if ([identifier hasPrefix:@"quilt-loader-"]) return @"quilt";
    if ([identifier containsString:@"neoforge"]) return @"neoforge";
    if ([identifier containsString:@"forge"]) return @"forge";
    return nil;
}

+ (NSString *)gameVersion {
    NSString *identifier = self.versionID;
    if (!identifier.length) return nil;

    // The selected loader JSON may not exist yet (fresh install/profile).
    // Never pass nil data to NSJSONSerialization: it throws NSInvalidArgumentException.
    const char *gameDir = getenv("POJAV_GAME_DIR");
    if (gameDir && gameDir[0] != '\0') {
        NSString *root = [NSString stringWithUTF8String:gameDir];
        NSString *jsonPath = [[root stringByAppendingPathComponent:
            [NSString stringWithFormat:@"versions/%@/%@.json", identifier, identifier]] stringByStandardizingPath];
        NSData *jsonData = [NSData dataWithContentsOfFile:jsonPath];
        if (jsonData.length) {
            id parsed = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
            NSDictionary *versionJSON = [parsed isKindOfClass:NSDictionary.class] ? parsed : nil;
            NSString *inherited = [versionJSON[@"inheritsFrom"] isKindOfClass:NSString.class]
                ? versionJSON[@"inheritsFrom"] : nil;
            if (inherited.length) return inherited;
        }
    }

    NSString *loader = self.loader;
    if ([loader isEqualToString:@"fabric"] || [loader isEqualToString:@"quilt"]) {
        // Accept loader versions with optional patch/build and prerelease suffixes.
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:fabric|quilt)-loader-[0-9]+(?:\\.[0-9]+)+(?:[-+][A-Za-z0-9._-]+)?-(1\\.[0-9]+(?:\\.[0-9]+)?)$"
            options:0 error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:identifier options:0 range:NSMakeRange(0, identifier.length)];
        return match ? [identifier substringWithRange:[match rangeAtIndex:1]] : nil;
    }
    if ([loader isEqualToString:@"forge"]) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
            @"^(1\\.[0-9]+(?:\\.[0-9]+)?)-forge-" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:identifier options:0 range:NSMakeRange(0, identifier.length)];
        return match ? [identifier substringWithRange:[match rangeAtIndex:1]] : nil;
    }
    if ([loader isEqualToString:@"neoforge"]) {
        // NeoForge 20.x targets MC 1.20.x; 21.x targets MC 1.21.x.
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
            @"^neoforge-([0-9]+)\\.([0-9]+)" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:identifier options:0 range:NSMakeRange(0, identifier.length)];
        if (!match) return nil;
        NSInteger major = [[identifier substringWithRange:[match rangeAtIndex:1]] integerValue];
        NSInteger minor = [[identifier substringWithRange:[match rangeAtIndex:2]] integerValue];
        if (major != 20 && major != 21) return nil;
        return [NSString stringWithFormat:@"1.%ld.%ld", (long)major, (long)minor];
    }
    return nil;
}

+ (BOOL)installLoader:(NSString *)loader gameVersion:(NSString *)gameVersion error:(NSString **)error {
    NSDictionary *endpoint = FabricUtils.endpoints[[loader isEqualToString:@"quilt"] ? @"Quilt" : @"Fabric"];
    NSString *game = [gameVersion stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    NSArray *list = [self getURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@/%@", endpoint[@"loader"], game]] error:error];
    if (![list isKindOfClass:NSArray.class] || !list.count) {
        if (error && !*error) *error = [NSString stringWithFormat:@"No %@ loader exists for Minecraft %@.", loader, gameVersion];
        return NO;
    }
    NSString *loaderVersion = nil;
    for (NSDictionary *entry in list) {
        NSDictionary *info = entry[@"loader"];
        NSString *candidate = info[@"version"];
        BOOL stable = info[@"stable"] ? [info[@"stable"] boolValue] : ![candidate containsString:@"-"];
        if (stable) { loaderVersion = candidate; break; }
    }
    if (!loaderVersion) loaderVersion = list.firstObject[@"loader"][@"version"];

    NSString *profileURL = [NSString stringWithFormat:endpoint[@"json"], game, loaderVersion];
    NSDictionary *json = [self getURL:[NSURL URLWithString:profileURL] error:error];
    if (![json isKindOfClass:NSDictionary.class] || !json[@"id"]) {
        if (error && !*error) *error = @"The loader profile could not be downloaded.";
        return NO;
    }
    NSString *jsonPath = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("POJAV_GAME_DIR"), json[@"id"]];
    [NSFileManager.defaultManager createDirectoryAtPath:jsonPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *saveError = saveJSONToFile(json, jsonPath);
    if (saveError) {
        if (error) *error = saveError.localizedDescription;
        return NO;
    }
    [self ensureProfile];
    PLProfiles.current.profiles[kModdedProfileName][@"lastVersionId"] = json[@"id"];
    PLProfiles.current.selectedProfileName = kModdedProfileName;
    return YES;
}

#pragma mark - Network

+ (NSData *)dataFromURL:(NSURL *)url error:(NSString **)error {
    if (!url) {
        if (error) *error = @"Invalid download address.";
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"Vensis-iOS/Malizia (ZENITH NEXUS iOS launcher)" forHTTPHeaderField:@"User-Agent"];
    __block NSData *result = nil;
    __block NSString *failure = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *requestError) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (requestError) failure = requestError.localizedDescription;
        else if (status < 200 || status >= 300) failure = [NSString stringWithFormat:@"Server returned HTTP %ld.", (long)status];
        else result = data;
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (error && failure) *error = failure;
    return result;
}

+ (id)getURL:(NSURL *)url error:(NSString **)error {
    NSData *data = [self dataFromURL:url error:error];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

+ (id)getJSON:(NSString *)path query:(NSDictionary<NSString *, NSString *> *)query error:(NSString **)error {
    NSURLComponents *components = [NSURLComponents componentsWithString:[@"https://api.modrinth.com/v2/" stringByAppendingString:path]];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in query) [items addObject:[NSURLQueryItem queryItemWithName:key value:query[key]]];
    if (items.count) components.queryItems = items;
    return [self getURL:components.URL error:error];
}

#pragma mark - Compatibility

+ (NSArray<NSString *> *)requiredLoadersForType:(NSString *)type {
    if ([type isEqualToString:@"datapack"]) return @[@"datapack"];
    if (![type isEqualToString:@"mod"]) return nil;
    NSString *loader = self.loader;
    if (!loader) return @[];
    // Quilt also runs Fabric mods
    return [loader isEqualToString:@"quilt"] ? @[@"quilt", @"fabric"] : @[loader];
}

+ (BOOL)isVersionCompatible:(NSDictionary *)version type:(NSString *)type {
    NSString *gameVersion = self.gameVersion;
    if (gameVersion && ![version[@"game_versions"] containsObject:gameVersion]) return NO;
    NSArray *required = [self requiredLoadersForType:type];
    if (!required) return YES;
    for (NSString *loader in required) {
        if ([version[@"loaders"] containsObject:loader]) return YES;
    }
    return NO;
}

#pragma mark - Manifest

+ (NSString *)manifestPath {
    return [self.gameDirectory stringByAppendingPathComponent:@"modrinth-installed.json"];
}

// projectID (plus world for data packs) -> entry
+ (NSMutableDictionary *)manifest {
    NSData *data = [NSData dataWithContentsOfFile:self.manifestPath];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] ? json : [NSMutableDictionary new];
}

+ (void)saveManifest:(NSDictionary *)manifest {
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:self.manifestPath atomically:YES];
}

+ (NSString *)keyForProject:(NSString *)projectID world:(NSString *)world type:(NSString *)type {
    return [type isEqualToString:@"datapack"] ? [NSString stringWithFormat:@"%@/%@", projectID, world] : projectID;
}

+ (NSString *)absolutePath:(NSString *)relative {
    return [self.gameDirectory stringByAppendingPathComponent:relative];
}

+ (BOOL)fileExistsForEntry:(NSDictionary *)entry {
    NSString *path = [self absolutePath:entry[@"path"]];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ||
        [NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingString:@".disabled"]];
}

#pragma mark - Install

+ (NSArray<NSString *> *)worlds {
    NSString *saves = [self absolutePath:@"saves"];
    NSMutableArray *worlds = [NSMutableArray array];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:saves error:nil]) {
        BOOL isDirectory = NO;
        [NSFileManager.defaultManager fileExistsAtPath:[saves stringByAppendingPathComponent:name] isDirectory:&isDirectory];
        if (isDirectory) [worlds addObject:name];
    }
    return [worlds sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

+ (NSString *)folderForType:(NSString *)type world:(NSString *)world {
    if ([type isEqualToString:@"mod"]) return @"mods";
    if ([type isEqualToString:@"resourcepack"]) return @"resourcepacks";
    if ([type isEqualToString:@"shader"]) return @"shaderpacks";
    if ([type isEqualToString:@"datapack"] && world.length) {
        return [NSString stringWithFormat:@"saves/%@/datapacks", world.lastPathComponent];
    }
    return nil;
}

+ (NSDictionary *)primaryFile:(NSDictionary *)version {
    for (NSDictionary *file in version[@"files"]) {
        if ([file[@"primary"] boolValue]) return file;
    }
    return [version[@"files"] firstObject];
}

+ (NSArray *)compatibleVersionsForProject:(NSString *)projectID type:(NSString *)type error:(NSString **)error {
    NSArray *versions = [self getJSON:[NSString stringWithFormat:@"project/%@/version", projectID] query:nil error:error];
    if (![versions isKindOfClass:NSArray.class]) return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *version in versions) {
        if ([self isVersionCompatible:version type:type]) [result addObject:version];
    }
    return result;
}

// Adds the version and everything it requires to plan. Nothing is downloaded yet.
+ (BOOL)resolve:(NSDictionary *)version project:(NSString *)projectID type:(NSString *)type world:(NSString *)world
           plan:(NSMutableDictionary *)plan installed:(NSDictionary *)installed error:(NSString **)error {
    NSString *key = [self keyForProject:projectID world:world type:type];
    if (plan[key]) return YES;

    NSDictionary *project = [self getJSON:[@"project/" stringByAppendingString:projectID] query:nil error:error];
    if (![project isKindOfClass:NSDictionary.class]) return NO;
    NSString *title = project[@"title"] ?: projectID;

    if (![self isVersionCompatible:version type:type]) {
        if (error) *error = [NSString stringWithFormat:@"%@ has no build for this Minecraft version and loader.", title];
        return NO;
    }
    NSDictionary *file = [self primaryFile:version];
    NSString *folder = [self folderForType:type world:world];
    NSString *filename = [file[@"filename"] lastPathComponent];
    if (!folder || !filename.length || [filename hasPrefix:@"."]) {
        if (error) *error = [NSString stringWithFormat:@"%@ has no installable file.", title];
        return NO;
    }
    plan[key] = @{
        @"projectID": projectID,
        @"versionID": version[@"id"],
        @"versionNumber": version[@"version_number"] ?: @"",
        @"title": title,
        @"type": type,
        @"world": world ?: @"",
        @"path": [folder stringByAppendingPathComponent:filename],
        @"file": file
    };

    for (NSDictionary *dependency in version[@"dependencies"]) {
        NSString *kind = dependency[@"dependency_type"];
        id dependencyVersionID = dependency[@"version_id"];
        id dependencyProjectID = dependency[@"project_id"];
        BOOL hasVersion = [dependencyVersionID isKindOfClass:NSString.class];
        BOOL hasProject = [dependencyProjectID isKindOfClass:NSString.class];

        if ([kind isEqualToString:@"incompatible"] && hasProject) {
            NSDictionary *conflict = installed[dependencyProjectID] ?: plan[dependencyProjectID];
            if (conflict) {
                if (error) *error = [NSString stringWithFormat:@"%@ is incompatible with %@. Remove it first.", title, conflict[@"title"]];
                return NO;
            }
        }
        if (![kind isEqualToString:@"required"]) continue;

        NSDictionary *dependencyVersion = nil;
        if (hasVersion) {
            dependencyVersion = [self getJSON:[@"version/" stringByAppendingString:dependencyVersionID] query:nil error:error];
            if (![dependencyVersion isKindOfClass:NSDictionary.class]) return NO;
            dependencyProjectID = dependencyVersion[@"project_id"];
        } else if (!hasProject) {
            continue; // external dependency that Modrinth does not host
        }

        NSArray *loaders = dependencyVersion[@"loaders"];
        NSString *dependencyType = @"mod";
        if ([type isEqualToString:@"datapack"] && (!loaders || [loaders containsObject:@"datapack"])) dependencyType = @"datapack";
        if ([loaders containsObject:@"minecraft"]) dependencyType = @"resourcepack";

        NSString *dependencyKey = [self keyForProject:dependencyProjectID world:world type:dependencyType];
        NSDictionary *existing = installed[dependencyKey];
        if (existing && [self fileExistsForEntry:existing] &&
            (!hasVersion || [existing[@"versionID"] isEqual:dependencyVersionID])) {
            continue;
        }
        // A pinned version that does not fit this profile falls back to the newest one that does
        if (!dependencyVersion || ![self isVersionCompatible:dependencyVersion type:dependencyType]) {
            NSArray *candidates = [self compatibleVersionsForProject:dependencyProjectID type:dependencyType error:error];
            if (!candidates.count) {
                if (error && !*error) *error = [NSString stringWithFormat:@"A dependency of %@ has no compatible version.", title];
                return NO;
            }
            dependencyVersion = candidates.firstObject;
        }
        if (![self resolve:dependencyVersion project:dependencyProjectID type:dependencyType world:world plan:plan installed:installed error:error]) return NO;
    }
    return YES;
}

+ (NSString *)sha1:(NSData *)data {
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *result = [NSMutableString string];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [result appendFormat:@"%02x", digest[i]];
    return result;
}

+ (NSString *)installVersion:(NSDictionary *)version project:(NSString *)projectID type:(NSString *)type world:(NSString *)world error:(NSString **)error {
    [self ensureProfile];
    if ([type isEqualToString:@"mod"] && !self.loader) {
        if (error) *error = @"The Modded profile has no mod loader yet. Tap Setup in the Modrinth Library first.";
        return nil;
    }
    NSMutableDictionary *manifest = [self manifest];
    NSMutableDictionary *plan = [NSMutableDictionary new];
    if (![self resolve:version project:projectID type:type world:world plan:plan installed:manifest error:error]) return nil;

    // Download and verify everything before touching the profile
    NSString *staging = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtPath:staging withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *staged = [NSMutableDictionary new];
    for (NSString *key in plan) {
        NSDictionary *file = plan[key][@"file"];
        NSData *data = [self dataFromURL:[NSURL URLWithString:file[@"url"]] error:error];
        NSString *expected = file[@"hashes"][@"sha1"];
        if (data && expected && ![[self sha1:data] isEqualToString:expected]) {
            if (error) *error = [NSString stringWithFormat:@"%@ was corrupted while downloading.", plan[key][@"title"]];
            data = nil;
        }
        NSString *temporary = [staging stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        if (!data || ![data writeToFile:temporary atomically:YES]) {
            if (error && !*error) *error = @"The download could not be saved.";
            [NSFileManager.defaultManager removeItemAtPath:staging error:nil];
            return nil;
        }
        staged[key] = temporary;
    }

    NSMutableArray *titles = [NSMutableArray array];
    for (NSString *key in plan) {
        NSMutableDictionary *entry = [plan[key] mutableCopy];
        [entry removeObjectForKey:@"file"];
        NSString *destination = [self absolutePath:entry[@"path"]];
        [NSFileManager.defaultManager createDirectoryAtPath:destination.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        // Replace the previous version of the same project
        if (manifest[key]) [self deleteFilesForPath:manifest[key][@"path"]];
        [self deleteFilesForPath:entry[@"path"]];
        NSError *moveError = nil;
        if (![NSFileManager.defaultManager moveItemAtPath:staged[key] toPath:destination error:&moveError]) {
            if (error) *error = moveError.localizedDescription;
            [self saveManifest:manifest];
            [NSFileManager.defaultManager removeItemAtPath:staging error:nil];
            return nil;
        }
        manifest[key] = entry;
        [titles addObject:entry[@"title"]];
    }
    [self saveManifest:manifest];
    [NSFileManager.defaultManager removeItemAtPath:staging error:nil];
    return [NSString stringWithFormat:@"Installed: %@", [titles componentsJoinedByString:@", "]];
}

#pragma mark - Installed

+ (void)deleteFilesForPath:(NSString *)relative {
    if (!relative.length || [relative containsString:@".."]) return;
    NSString *path = [self absolutePath:relative];
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    [NSFileManager.defaultManager removeItemAtPath:[path stringByAppendingString:@".disabled"] error:nil];
}

+ (NSArray<NSDictionary *> *)installedItems {
    NSDictionary *manifest = [self manifest];
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *tracked = [NSMutableSet set];
    for (NSString *key in manifest) {
        NSDictionary *entry = manifest[key];
        if (![self fileExistsForEntry:entry]) continue;
        NSMutableDictionary *item = [entry mutableCopy];
        item[@"key"] = key;
        item[@"enabled"] = @([NSFileManager.defaultManager fileExistsAtPath:[self absolutePath:entry[@"path"]]]);
        [tracked addObject:entry[@"path"]];
        [items addObject:item];
    }
    // Files the user added by hand
    for (NSString *folder in @[@"mods", @"resourcepacks", @"shaderpacks"]) {
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self absolutePath:folder] error:nil]) {
            BOOL disabled = [name hasSuffix:@".disabled"];
            NSString *base = disabled ? [name substringToIndex:name.length - 9] : name;
            NSString *extension = base.pathExtension.lowercaseString;
            if (![extension isEqualToString:@"jar"] && ![extension isEqualToString:@"zip"]) continue;
            NSString *relative = [folder stringByAppendingPathComponent:base];
            if ([tracked containsObject:relative]) continue;
            [items addObject:@{@"title": base, @"path": relative, @"enabled": @(!disabled)}];
        }
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"title"] localizedStandardCompare:b[@"title"]];
    }];
    return items;
}

+ (BOOL)setEnabled:(BOOL)enabled item:(NSDictionary *)item {
    NSString *path = [self absolutePath:item[@"path"]];
    NSString *disabled = [path stringByAppendingString:@".disabled"];
    return [NSFileManager.defaultManager moveItemAtPath:enabled ? disabled : path toPath:enabled ? path : disabled error:nil];
}

+ (BOOL)removeItem:(NSDictionary *)item {
    [self deleteFilesForPath:item[@"path"]];
    if (item[@"key"]) {
        NSMutableDictionary *manifest = [self manifest];
        [manifest removeObjectForKey:item[@"key"]];
        [self saveManifest:manifest];
    }
    return ![self fileExistsForEntry:item];
}

+ (NSDictionary *)updateForItem:(NSDictionary *)item error:(NSString **)error {
    NSArray *versions = [self compatibleVersionsForProject:item[@"projectID"] type:item[@"type"] error:error];
    // Releases only, unless the project has nothing else
    NSDictionary *newest = versions.firstObject;
    for (NSDictionary *version in versions) {
        if ([version[@"version_type"] isEqualToString:@"release"]) { newest = version; break; }
    }
    return newest && ![newest[@"id"] isEqual:item[@"versionID"]] ? newest : nil;
}

@end
