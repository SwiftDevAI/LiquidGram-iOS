#import <Foundation/Foundation.h>
#import <Security/Security.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

// Exported C wrappers (exact byte-length matched to _SecItem* for zero-shift LC_DYLD_CHAINED_FIXUPS binding on iOS 27!)
__attribute__((visibility("default")))
OSStatus LG_SecIAdd(CFDictionaryRef attributes, CFTypeRef * _Nullable result);

__attribute__((visibility("default")))
OSStatus LG_SecICopyMatching(CFDictionaryRef query, CFTypeRef * _Nullable result);

__attribute__((visibility("default")))
OSStatus LG_SecIUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate);

__attribute__((visibility("default")))
OSStatus LG_SecIDelete(CFDictionaryRef query);

#ifdef __cplusplus
}
#endif

@interface LGSideloadFix : NSObject

/**
 * Installs Sideload Sandbox fixes before UIApplicationMain (zero vm_protect / zero __DATA_CONST mutation):
 *  1. Redirects nil `-[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]`
 *     to a persistent writable directory inside the app's own Documents sandbox.
 *  2. Redirects unentitled `group.*` suite names in `-[NSUserDefaults initWithSuiteName:]`.
 *  (Keychain -34018 recovery is bound natively by dyld4 via LG_SecI* chained-fixups exports above.)
 */
+ (void)install;

@end

NS_ASSUME_NONNULL_END
