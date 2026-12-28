#import <UIKit/UIKit.h>

// Description, screenshots and versions of one Modrinth project
@interface ModrinthProjectViewController : UITableViewController
- (instancetype)initWithProjectID:(NSString *)projectID type:(NSString *)type title:(NSString *)title;
@end
