#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import <spawn.h>
#import <sys/wait.h>
#import <substrate.h>
#import <roothide.h>

#ifndef KING_POSIX_SPAWN
#define KING_POSIX_SPAWN posix_spawn
#endif

#ifndef KING_WAIT_PID
#define KING_WAIT_PID waitpid
#endif

static NSString *const KingFallbackDomain = @"com.snail.autovpnpref";
static BOOL KingHooksInstalled = NO;

typedef id (*KingReadPreferenceIMP)(id, SEL, id);
typedef void (*KingSetPreferenceIMP)(id, SEL, id, id);
typedef void (*KingVoidIMP)(id, SEL);

static KingReadPreferenceIMP KingOriginalReadPreference;
static KingSetPreferenceIMP KingOriginalSetPreference;
static KingVoidIMP KingOriginalRespring;

static NSDictionary *KingSpecifierProperties(id specifier) {
    if (specifier == nil || ![specifier respondsToSelector:@selector(properties)]) {
        return nil;
    }
    id properties = [specifier properties];
    return [properties isKindOfClass:[NSDictionary class]] ? properties : nil;
}

static id KingReadPreference(id self, SEL _cmd, id specifier) {
    NSDictionary *properties = KingSpecifierProperties(specifier);
    NSString *key = properties[@"key"];
    NSString *domain = properties[@"defaults"];
    if (![key isKindOfClass:[NSString class]] || key.length == 0) {
        return KingOriginalReadPreference ? KingOriginalReadPreference(self, _cmd, specifier) : nil;
    }
    if (![domain isKindOfClass:[NSString class]] || domain.length == 0) {
        domain = KingFallbackDomain;
    }

    CFTypeRef storedValue = CFPreferencesCopyAppValue(
        (__bridge CFStringRef)key,
        (__bridge CFStringRef)domain
    );
    if (storedValue != NULL) {
        return CFBridgingRelease(storedValue);
    }
    id defaultValue = properties[@"default"];
    if (defaultValue != nil) {
        return defaultValue;
    }
    return KingOriginalReadPreference ? KingOriginalReadPreference(self, _cmd, specifier) : nil;
}

static void KingSetPreference(id self, SEL _cmd, id value, id specifier) {
    NSDictionary *properties = KingSpecifierProperties(specifier);
    NSString *key = properties[@"key"];
    NSString *domain = properties[@"defaults"];
    if (![key isKindOfClass:[NSString class]] || key.length == 0) {
        if (KingOriginalSetPreference) {
            KingOriginalSetPreference(self, _cmd, value, specifier);
        }
        return;
    }
    if (![domain isKindOfClass:[NSString class]] || domain.length == 0) {
        domain = KingFallbackDomain;
    }

    CFPreferencesSetAppValue(
        (__bridge CFStringRef)key,
        (__bridge CFPropertyListRef)value,
        (__bridge CFStringRef)domain
    );
    Boolean synchronized = CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
    if (!synchronized) {
        NSLog(@"[AutoVPNKingSupport] CFPreferencesAppSynchronize failed for %@/%@", domain, key);
    }

    NSString *notification = properties[@"PostNotification"];
    if ([notification isKindOfClass:[NSString class]] && notification.length > 0) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)notification,
            NULL,
            NULL,
            true
        );
    }
}

static int KingSpawnAndWait(const char *path, char *const arguments[]) {
    pid_t process = -1;
    int result = KING_POSIX_SPAWN(&process, path, NULL, NULL, arguments, NULL);
    if (result != 0) {
        return result;
    }
    int status = 0;
    if (KING_WAIT_PID(process, &status, 0) < 0) {
        return -1;
    }
    if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        return 0;
    }
    return -1;
}

static void KingRespring(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    (void)KingOriginalRespring;

    const char *killallPath = jbroot("/usr/bin/killall");
    char *killallArguments[] = {(char *)killallPath, "-9", "SpringBoard", NULL};
    int result = KingSpawnAndWait(killallPath, killallArguments);
    if (result == 0) {
        return;
    }

    const char *sbreloadPath = jbroot("/usr/bin/sbreload");
    char *sbreloadArguments[] = {(char *)sbreloadPath, NULL};
    result = KingSpawnAndWait(sbreloadPath, sbreloadArguments);
    if (result != 0) {
        NSLog(@"[AutoVPNKingSupport] Respring failed: killall and sbreload were unavailable (status %d)", result);
    }
}

static void KingInstallHooksIfControllerLoaded(void) {
    if (KingHooksInstalled) {
        return;
    }
    Class controller = objc_getClass("AVPRootListController");
    if (controller == Nil) {
        return;
    }

    Method readMethod = class_getInstanceMethod(controller, @selector(readPreferenceValue:));
    Method setMethod = class_getInstanceMethod(controller, @selector(setPreferenceValue:specifier:));
    Method respringMethod = class_getInstanceMethod(controller, @selector(respring));
    if (readMethod == NULL || setMethod == NULL || respringMethod == NULL) {
        return;
    }

    MSHookMessageEx(
        controller,
        @selector(readPreferenceValue:),
        (IMP)KingReadPreference,
        (IMP *)&KingOriginalReadPreference
    );
    MSHookMessageEx(
        controller,
        @selector(setPreferenceValue:specifier:),
        (IMP)KingSetPreference,
        (IMP *)&KingOriginalSetPreference
    );
    MSHookMessageEx(
        controller,
        @selector(respring),
        (IMP)KingRespring,
        (IMP *)&KingOriginalRespring
    );
    KingHooksInstalled = YES;
    NSLog(@"[AutoVPNKingSupport] Installed preference persistence and RootHide respring hooks");
}

static void KingImageAdded(const struct mach_header *header, intptr_t slide) {
    (void)header;
    (void)slide;
    KingInstallHooksIfControllerLoaded();
}

__attribute__((constructor)) static void KingSupportInitialize(void) {
    NSString *bundleIdentifier = [[NSBundle mainBundle] bundleIdentifier];
    if (![bundleIdentifier isEqualToString:@"com.apple.Preferences"]) {
        return;
    }
    _dyld_register_func_for_add_image(KingImageAdded);
}
