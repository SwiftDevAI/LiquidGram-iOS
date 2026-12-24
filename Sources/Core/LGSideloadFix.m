#import "LGSideloadFix.h"
#import <Security/Security.h>
#import <objc/runtime.h>

#pragma mark - Exported Keychain -34018 (errSecMissingEntitlement) Wrappers (Zero vm_protect / iOS 27 SPTM Safe)

static CFDictionaryRef lg_copyDictStrippingAccessGroup(CFDictionaryRef dict) {
    if (!dict) return NULL;
    NSMutableDictionary *m = [((__bridge NSDictionary *)dict) mutableCopy];
    [m removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
    return (__bridge_retained CFDictionaryRef)m;
}

extern OSStatus LG_SecICopyMatching(CFDictionaryRef query, CFTypeRef *result);
extern OSStatus LG_SecIAdd(CFDictionaryRef attributes, CFTypeRef *result);
extern OSStatus LG_SecIUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate);
extern OSStatus LG_SecIDelete(CFDictionaryRef query);

__attribute__((visibility("default"), used))
OSStatus LG_SecICopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    OSStatus st = SecItemCopyMatching(query, result);
    if (st == errSecMissingEntitlement && query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(query);
        st = SecItemCopyMatching(clean, result);
        if (clean) CFRelease(clean);
    }
    return st;
}

__attribute__((visibility("default"), used))
OSStatus LG_SecIAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    OSStatus st = SecItemAdd(attributes, result);
    if (st == errSecMissingEntitlement && attributes && CFDictionaryContainsKey(attributes, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(attributes);
        st = SecItemAdd(clean, result);
        if (clean) CFRelease(clean);
    }
    return st;
}

__attribute__((visibility("default"), used))
OSStatus LG_SecIUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    OSStatus st = SecItemUpdate(query, attributesToUpdate);
    if (st == errSecMissingEntitlement &&
        ((query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) ||
         (attributesToUpdate && CFDictionaryContainsKey(attributesToUpdate, kSecAttrAccessGroup)))) {
        CFDictionaryRef cleanQ = lg_copyDictStrippingAccessGroup(query);
        CFDictionaryRef cleanA = lg_copyDictStrippingAccessGroup(attributesToUpdate);
        st = SecItemUpdate(cleanQ ?: query, cleanA ?: attributesToUpdate);
        if (cleanQ) CFRelease(cleanQ);
        if (cleanA) CFRelease(cleanA);
    }
    return st;
}

__attribute__((visibility("default"), used))
OSStatus LG_SecIDelete(CFDictionaryRef query) {
    OSStatus st = SecItemDelete(query);
    if (st == errSecMissingEntitlement && query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(query);
        st = SecItemDelete(clean);
        if (clean) CFRelease(clean);
    }
    return st;
}

#pragma mark - App Group Container & NSUserDefaults Sideload Hooks

static NSURL *(*orig_containerURLForGroup)(NSFileManager *, SEL, NSString *) = NULL;
static NSMutableDictionary<NSString *, NSNumber *> *gGroupEntitlementCache = nil;

static BOOL lg_isAppGroupEntitled(NSString *groupId) {
    if (groupId.length == 0) return NO;
    if (!gGroupEntitlementCache) {
        gGroupEntitlementCache = [NSMutableDictionary dictionary];
    }
    @synchronized (gGroupEntitlementCache) {
        NSNumber *cached = gGroupEntitlementCache[groupId];
        if (cached != nil) {
            return cached.boolValue;
        }
    }
    NSURL *realURL = orig_containerURLForGroup
        ? orig_containerURLForGroup([NSFileManager defaultManager],
                                    @selector(containerURLForSecurityApplicationGroupIdentifier:),
                                    groupId)
        : nil;
    BOOL entitled = (realURL != nil);
    @synchronized (gGroupEntitlementCache) {
        gGroupEntitlementCache[groupId] = @(entitled);
    }
    return entitled;
}

static NSURL *lg_fallbackSandboxGroupURL(NSString *groupIdentifier) {
    NSArray<NSURL *> *docs = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask];
    NSURL *baseDoc = docs.firstObject ?: [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    NSString *safeName = (groupIdentifier.length > 0)
        ? [groupIdentifier stringByReplacingOccurrencesOfString:@"/" withString:@"_"]
        : @"default.group";
    NSURL *groupURL = [[baseDoc URLByAppendingPathComponent:@"LiquidGramAppGroups" isDirectory:YES]
                       URLByAppendingPathComponent:safeName isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:groupURL
                             withIntermediateDirectories:YES
                                              attributes:nil
                                                   error:nil];
    return groupURL;
}

static NSURL *hook_containerURLForGroup(NSFileManager *self, SEL _cmd, NSString *groupIdentifier) {
    NSURL *realURL = orig_containerURLForGroup ? orig_containerURLForGroup(self, _cmd, groupIdentifier) : nil;
    if (realURL != nil) {
        return realURL;
    }
    return lg_fallbackSandboxGroupURL(groupIdentifier);
}

static id (*orig_initWithSuiteName)(NSUserDefaults *, SEL, NSString *) = NULL;

static id hook_initWithSuiteName(NSUserDefaults *self, SEL _cmd, NSString *suitename) {
    if (suitename.length > 0 && [suitename hasPrefix:@"group."] && !lg_isAppGroupEntitled(suitename)) {
        NSString *remapped = [@"lg_sideload_" stringByAppendingString:suitename];
        return orig_initWithSuiteName ? orig_initWithSuiteName(self, _cmd, remapped) : nil;
    }
    return orig_initWithSuiteName ? orig_initWithSuiteName(self, _cmd, suitename) : nil;
}

@implementation LGSideloadFix

+ (void)install {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gGroupEntitlementCache = [NSMutableDictionary dictionary];

        // 1. Hook NSFileManager -containerURLForSecurityApplicationGroupIdentifier:
        Method fmMethod = class_getInstanceMethod([NSFileManager class],
                                                  @selector(containerURLForSecurityApplicationGroupIdentifier:));
        if (fmMethod) {
            orig_containerURLForGroup = (NSURL *(*)(NSFileManager *, SEL, NSString *))method_getImplementation(fmMethod);
            method_setImplementation(fmMethod, (IMP)hook_containerURLForGroup);
        }

        // 2. Hook NSUserDefaults -initWithSuiteName:
        Method udMethod = class_getInstanceMethod([NSUserDefaults class], @selector(initWithSuiteName:));
        if (udMethod) {
            orig_initWithSuiteName = (id (*)(NSUserDefaults *, SEL, NSString *))method_getImplementation(udMethod);
            method_setImplementation(udMethod, (IMP)hook_initWithSuiteName);
        }
    });
}

@end
