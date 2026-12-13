#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGSideloadFix : NSObject

/**
 * Installs automatic Sideload Sandbox & Keychain fixes before UIApplicationMain:
 *  1. Redirects nil `-[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]`
 *     to a persistent writable directory inside the app's own Documents sandbox
 *     (preventing Telegram-iOS AppDelegate.swift:690 "Error 2" early return / black screen).
 *  2. Redirects unentitled `group.*` suite names in `-[NSUserDefaults initWithSuiteName:]`.
 *  3. Wraps Security.framework Keychain calls (`SecItemAdd`, `SecItemCopyMatching`,
 *     `SecItemUpdate`, `SecItemDelete`) via Mach-O lazy/non-lazy symbol rebinding so
 *     any `errSecMissingEntitlement (-34018)` seamlessly retries without `kSecAttrAccessGroup`.
 */
+ (void)install;

@end

NS_ASSUME_NONNULL_END
