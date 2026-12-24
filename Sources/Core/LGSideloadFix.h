#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGSideloadFix : NSObject

/**
 * Installs Sideload Sandbox fixes before UIApplicationMain (zero vm_protect / zero __DATA_CONST mutation):
 *  1. Redirects nil `-[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]`
 *     to a persistent writable directory inside the app's own Documents sandbox.
 *  2. Redirects unentitled `group.*` suite names in `-[NSUserDefaults initWithSuiteName:]`.
 *  (Keychain -34018 recovery is bound natively by dyld4 via LG_SecI* chained-fixups exports in LGSideloadFix.m.)
 */
+ (void)install;

@end

NS_ASSUME_NONNULL_END
