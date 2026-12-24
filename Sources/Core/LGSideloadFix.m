#import "LGSideloadFix.h"
#import <Security/Security.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#include <stdbool.h>
#include <string.h>

#pragma mark - Minimal arm64 Mach-O Symbol Rebinder (for Security.framework Keychain -34018 fix)

#ifndef MH_DYLIB_IN_CACHE
#define MH_DYLIB_IN_CACHE 0x80000000u
#endif

typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} LGRebindEntry;

static void lg_rebind_section(intptr_t slide,
                              const struct section_64 *section,
                              bool is_data_const,
                              const struct nlist_64 *symtab,
                              uint32_t nsyms,
                              const char *strtab,
                              uint32_t strsize,
                              const uint32_t *indirect_symtab,
                              uint32_t nindirectsyms,
                              const LGRebindEntry *entries,
                              size_t entry_count) {
    if (section->reserved1 >= nindirectsyms) return;
    const uint32_t *indirect_symbol_indices = indirect_symtab + section->reserved1;
    void **indirect_symbol_bindings = (void **)((uintptr_t)slide + (uintptr_t)section->addr);
    size_t count = (size_t)(section->size / sizeof(void *));
    if (count == 0) return;
    size_t max_avail = (size_t)(nindirectsyms - section->reserved1);
    if (count > max_avail) {
        count = max_avail;
    }

    for (size_t i = 0; i < count; i++) {
        uint32_t symtab_index = indirect_symbol_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS ||
            symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) ||
            symtab_index >= nsyms) {
            continue;
        }
        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        if (strtab_offset >= strsize) continue;
        const char *symbol_name = strtab + strtab_offset;
        if (symbol_name[0] == '\0' || symbol_name[1] == '\0') continue;

        for (size_t j = 0; j < entry_count; j++) {
            if (strcmp(&symbol_name[1], entries[j].name) == 0) {
                if (is_data_const) {
                    // Only unprotect the single 16 KB page containing a matched SecItem* slot
                    vm_address_t slot_page = trunc_page((vm_address_t)&indirect_symbol_bindings[i]);
                    kern_return_t kr = vm_protect(mach_task_self(),
                                                  slot_page,
                                                  vm_page_size,
                                                  false,
                                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
                    if (kr != KERN_SUCCESS) {
                        break;
                    }
                }
                if (entries[j].replaced != NULL && *(entries[j].replaced) == NULL &&
                    indirect_symbol_bindings[i] != NULL &&
                    indirect_symbol_bindings[i] != entries[j].replacement) {
                    *(entries[j].replaced) = indirect_symbol_bindings[i];
                }
                if (indirect_symbol_bindings[i] != entries[j].replacement) {
                    indirect_symbol_bindings[i] = entries[j].replacement;
                }
                break;
            }
        }
    }
}

static const LGRebindEntry *gKeychainEntries = NULL;
static size_t gKeychainEntryCount = 0;

static void lg_rebind_image(const struct mach_header *mh, intptr_t slide) {
    if (!gKeychainEntries || !mh || mh->magic != MH_MAGIC_64) return;
    // CRITICAL FOR iOS 16–26: Never touch Apple's arm64e split dyld shared cache (including /private/preboot Cryptexes)!
    if ((mh->flags & MH_DYLIB_IN_CACHE) != 0) return;

    const struct mach_header_64 *header = (const struct mach_header_64 *)mh;

    Dl_info info;
    if (dladdr(header, &info) == 0 || info.dli_fname == NULL) {
        return;
    }
    // STRICT WHITELIST: Only inspect binaries physically inside Payload/<App>.app/, excluding LiquidGram itself
    if (strstr(info.dli_fname, ".app/") == NULL ||
        strstr(info.dli_fname, "LiquidGram") != NULL) {
        return;
    }

    const struct segment_command_64 *linkedit_segment = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;

    uintptr_t cur = (uintptr_t)header + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmdsize < sizeof(struct load_command)) return;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) {
                linkedit_segment = seg;
            }
        } else if (lc->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)lc;
        } else if (lc->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)lc;
        }
        cur += lc->cmdsize;
    }

    if (!linkedit_segment || !symtab_cmd || !dysymtab_cmd || dysymtab_cmd->nindirectsyms == 0) {
        return;
    }

    uint64_t le_start = linkedit_segment->fileoff;
    uint64_t le_end = linkedit_segment->fileoff + linkedit_segment->filesize;
    if ((uint64_t)symtab_cmd->symoff < le_start ||
        (uint64_t)symtab_cmd->symoff + (uint64_t)symtab_cmd->nsyms * sizeof(struct nlist_64) > le_end ||
        (uint64_t)symtab_cmd->stroff < le_start ||
        (uint64_t)symtab_cmd->stroff + (uint64_t)symtab_cmd->strsize > le_end ||
        (uint64_t)dysymtab_cmd->indirectsymoff < le_start ||
        (uint64_t)dysymtab_cmd->indirectsymoff + (uint64_t)dysymtab_cmd->nindirectsyms * sizeof(uint32_t) > le_end) {
        return;
    }

    uintptr_t linkedit_base = (uintptr_t)slide + (uintptr_t)linkedit_segment->vmaddr - (uintptr_t)linkedit_segment->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
    const char *strtab = (const char *)(linkedit_base + symtab_cmd->stroff);
    const uint32_t *indirect_symtab = (const uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    cur = (uintptr_t)header + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            bool is_data = (strcmp(seg->segname, SEG_DATA) == 0);
            bool is_data_const = (strcmp(seg->segname, "__DATA_CONST") == 0);
            if (is_data || is_data_const) {
                const struct section_64 *sects = (const struct section_64 *)((uintptr_t)seg + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    uint32_t stype = sects[j].flags & SECTION_TYPE;
                    if (stype == S_LAZY_SYMBOL_POINTERS || stype == S_NON_LAZY_SYMBOL_POINTERS) {
                        lg_rebind_section(slide, &sects[j], is_data_const,
                                          symtab, symtab_cmd->nsyms,
                                          strtab, symtab_cmd->strsize,
                                          indirect_symtab, dysymtab_cmd->nindirectsyms,
                                          gKeychainEntries, gKeychainEntryCount);
                    }
                }
            }
        }
        cur += lc->cmdsize;
    }
}

#pragma mark - Keychain -34018 (errSecMissingEntitlement) Sideload Wrappers

static OSStatus (*orig_SecItemCopyMatching)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_SecItemAdd)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_SecItemUpdate)(CFDictionaryRef, CFDictionaryRef) = NULL;
static OSStatus (*orig_SecItemDelete)(CFDictionaryRef) = NULL;

static CFDictionaryRef lg_copyDictStrippingAccessGroup(CFDictionaryRef dict) {
    if (!dict) return NULL;
    NSMutableDictionary *m = [((__bridge NSDictionary *)dict) mutableCopy];
    [m removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
    return (__bridge_retained CFDictionaryRef)m;
}

static OSStatus hook_SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    if (!orig_SecItemCopyMatching) return errSecUnimplemented;
    OSStatus st = orig_SecItemCopyMatching(query, result);
    if (st == errSecMissingEntitlement && query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(query);
        st = orig_SecItemCopyMatching(clean, result);
        if (clean) CFRelease(clean);
    }
    return st;
}

static OSStatus hook_SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    if (!orig_SecItemAdd) return errSecUnimplemented;
    OSStatus st = orig_SecItemAdd(attributes, result);
    if (st == errSecMissingEntitlement && attributes && CFDictionaryContainsKey(attributes, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(attributes);
        st = orig_SecItemAdd(clean, result);
        if (clean) CFRelease(clean);
    }
    return st;
}

static OSStatus hook_SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    if (!orig_SecItemUpdate) return errSecUnimplemented;
    OSStatus st = orig_SecItemUpdate(query, attributesToUpdate);
    if (st == errSecMissingEntitlement &&
        ((query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) ||
         (attributesToUpdate && CFDictionaryContainsKey(attributesToUpdate, kSecAttrAccessGroup)))) {
        CFDictionaryRef cleanQ = lg_copyDictStrippingAccessGroup(query);
        CFDictionaryRef cleanA = lg_copyDictStrippingAccessGroup(attributesToUpdate);
        st = orig_SecItemUpdate(cleanQ ?: query, cleanA ?: attributesToUpdate);
        if (cleanQ) CFRelease(cleanQ);
        if (cleanA) CFRelease(cleanA);
    }
    return st;
}

static OSStatus hook_SecItemDelete(CFDictionaryRef query) {
    if (!orig_SecItemDelete) return errSecUnimplemented;
    OSStatus st = orig_SecItemDelete(query);
    if (st == errSecMissingEntitlement && query && CFDictionaryContainsKey(query, kSecAttrAccessGroup)) {
        CFDictionaryRef clean = lg_copyDictStrippingAccessGroup(query);
        st = orig_SecItemDelete(clean);
        if (clean) CFRelease(clean);
    }
    return st;
}

#pragma mark - App Group Container & NSUserDefaults Sideload Hooks

static NSURL *(*orig_containerURLForGroup)(NSFileManager *, SEL, NSString *) = NULL;
static NSMutableDictionary<NSString *, NSNumber *> *gGroupEntitlementCache = nil;

static BOOL lg_isAppGroupEntitled(NSString *groupId) {
    if (groupId.length == 0) return NO;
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
        if (!gGroupEntitlementCache) {
            gGroupEntitlementCache = [NSMutableDictionary dictionary];
        }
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

        // 3. Seed fallback originals from dlsym and register Keychain -34018 recovery hooks
        orig_SecItemCopyMatching = dlsym(RTLD_DEFAULT, "SecItemCopyMatching");
        orig_SecItemAdd          = dlsym(RTLD_DEFAULT, "SecItemAdd");
        orig_SecItemUpdate       = dlsym(RTLD_DEFAULT, "SecItemUpdate");
        orig_SecItemDelete       = dlsym(RTLD_DEFAULT, "SecItemDelete");

        static LGRebindEntry entries[] = {
            { "SecItemCopyMatching", (void *)hook_SecItemCopyMatching, (void **)&orig_SecItemCopyMatching },
            { "SecItemAdd",          (void *)hook_SecItemAdd,          (void **)&orig_SecItemAdd },
            { "SecItemUpdate",       (void *)hook_SecItemUpdate,       (void **)&orig_SecItemUpdate },
            { "SecItemDelete",       (void *)hook_SecItemDelete,       (void **)&orig_SecItemDelete },
        };
        gKeychainEntries = entries;
        gKeychainEntryCount = sizeof(entries) / sizeof(entries[0]);
        _dyld_register_func_for_add_image(lg_rebind_image);
    });
}

@end
