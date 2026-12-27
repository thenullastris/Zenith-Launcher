#import <Foundation/Foundation.h>

extern NSString * const kModdedProfileName;

// Everything Modrinth does to the Modded profile. Methods marked "blocking"
// use the network and must be called off the main thread.
@interface ModrinthManager : NSObject

+ (NSString *)gameDirectory;
+ (void)ensureProfile;

// Read from the Modded profile's version ID. nil when it is plain Vanilla.
+ (NSString *)loader;
+ (NSString *)gameVersion;

// blocking: installs Fabric or Quilt and points the Modded profile at it
+ (BOOL)installLoader:(NSString *)loader gameVersion:(NSString *)gameVersion error:(NSString **)error;

// blocking
+ (id)getJSON:(NSString *)path query:(NSDictionary<NSString *, NSString *> *)query error:(NSString **)error;

// Loaders a version of this project type has to list to work in the profile.
// nil means the loader does not matter.
+ (NSArray<NSString *> *)requiredLoadersForType:(NSString *)type;
+ (BOOL)isVersionCompatible:(NSDictionary *)version type:(NSString *)type;

+ (NSArray<NSString *> *)worlds;

// blocking: installs a version and its required dependencies. Returns a summary.
+ (NSString *)installVersion:(NSDictionary *)version project:(NSString *)projectID type:(NSString *)type world:(NSString *)world error:(NSString **)error;

// Each entry: title, path (relative), enabled, and projectID/versionID/type when known
+ (NSArray<NSDictionary *> *)installedItems;
+ (BOOL)setEnabled:(BOOL)enabled item:(NSDictionary *)item;
+ (BOOL)removeItem:(NSDictionary *)item;
// blocking: newest compatible version if it differs from the installed one
+ (NSDictionary *)updateForItem:(NSDictionary *)item error:(NSString **)error;

@end
