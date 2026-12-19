#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <errno.h>
#import <spawn.h>
#import <stdio.h>
#import <string.h>
#import <sys/wait.h>
#import <unistd.h>

static NSInteger KingTestOriginalSetterCalls = 0;

@interface KingTestSpecifier : NSObject
- (instancetype)initWithProperties:(NSDictionary *)properties;
- (NSDictionary *)properties;
@end

@implementation KingTestSpecifier {
    NSDictionary *_testProperties;
}

- (instancetype)initWithProperties:(NSDictionary *)properties {
    self = [super init];
    if (self != nil) {
        _testProperties = [properties copy];
    }
    return self;
}

- (NSDictionary *)properties {
    return _testProperties;
}
@end

@interface AVPRootListController : NSObject
- (id)readPreferenceValue:(id)specifier;
- (void)setPreferenceValue:(id)value specifier:(id)specifier;
- (void)respring;
@end

@implementation AVPRootListController
- (id)readPreferenceValue:(id)specifier {
    (void)specifier;
    return @YES;
}

- (void)setPreferenceValue:(id)value specifier:(id)specifier {
    (void)value;
    (void)specifier;
    KingTestOriginalSetterCalls += 1;
}

- (void)respring {
}
@end

static int KingTestSpawnCalls = 0;
static int KingTestFailuresRemaining = 0;
static char KingTestSpawnPaths[4][1024];
static BOOL KingTestKillArgumentsValid = NO;
static BOOL KingTestSBReloadArgumentsValid = NO;

static int KingTestPosixSpawn(
    pid_t *process,
    const char *path,
    const posix_spawn_file_actions_t *fileActions,
    const posix_spawnattr_t *attributes,
    char *const arguments[],
    char *const environment[]
) {
    (void)fileActions;
    (void)attributes;
    (void)environment;
    int index = KingTestSpawnCalls;
    KingTestSpawnCalls += 1;
    if (index < 4) {
        snprintf(KingTestSpawnPaths[index], sizeof(KingTestSpawnPaths[index]), "%s", path);
    }
    if (index == 0) {
        KingTestKillArgumentsValid = arguments[0] != NULL && arguments[1] != NULL && arguments[2] != NULL
            && strcmp(arguments[1], "-9") == 0
            && strcmp(arguments[2], "SpringBoard") == 0
            && arguments[3] == NULL;
    }
    if (index == 1) {
        KingTestSBReloadArgumentsValid = arguments[0] != NULL && arguments[1] == NULL;
    }
    if (process != NULL) {
        *process = 4242;
    }
    if (KingTestFailuresRemaining > 0) {
        KingTestFailuresRemaining -= 1;
        return ENOENT;
    }
    return 0;
}

static pid_t KingTestWaitpid(pid_t process, int *status, int options) {
    (void)options;
    *status = 0;
    return process;
}

static void KingTestResetSpawn(void) {
    KingTestSpawnCalls = 0;
    KingTestFailuresRemaining = 0;
    memset(KingTestSpawnPaths, 0, sizeof(KingTestSpawnPaths));
    KingTestKillArgumentsValid = NO;
    KingTestSBReloadArgumentsValid = NO;
}

#include "../Support.m"

static void KingTestRequire(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
        exit(1);
    }
}

int main(void) {
    @autoreleasepool {
        NSString *domain = [NSString stringWithFormat:@"com.colorblack.autovpnking.test.%d", getpid()];
        NSString *key = @"isHideOriginalVPN";
        CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)domain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)domain);

        KingTestSpecifier *specifier = [[KingTestSpecifier alloc] initWithProperties:@{
            @"key": key,
            @"defaults": domain,
            @"default": @YES,
        }];

        KingInstallHooksIfControllerLoaded();
        KingTestRequire(KingHooksInstalled, @"The three controller methods were not hooked");

        AVPRootListController *firstController = [AVPRootListController new];
        id initialValue = [firstController readPreferenceValue:specifier];
        KingTestRequire([initialValue isEqual:@YES], @"Missing stored value should use the true default");

        [firstController setPreferenceValue:@NO specifier:specifier];
        KingTestRequire(KingTestOriginalSetterCalls == 0, @"The broken original setter was called");

        AVPRootListController *reopenedController = [AVPRootListController new];
        id persistedFalse = [reopenedController readPreferenceValue:specifier];
        KingTestRequire([persistedFalse isEqual:@NO], @"False reverted to the true default after reopening");

        CFTypeRef rawStoredValue = CFPreferencesCopyAppValue(
            (__bridge CFStringRef)key,
            (__bridge CFStringRef)domain
        );
        KingTestRequire(rawStoredValue != NULL, @"CFPreferences did not persist the false value");
        KingTestRequire(CFGetTypeID(rawStoredValue) == CFBooleanGetTypeID(), @"Stored value is not boolean");
        KingTestRequire(!CFBooleanGetValue(rawStoredValue), @"Raw persisted boolean is not false");
        CFRelease(rawStoredValue);

        [reopenedController setPreferenceValue:@YES specifier:specifier];
        id persistedTrue = [firstController readPreferenceValue:specifier];
        KingTestRequire([persistedTrue isEqual:@YES], @"True did not persist after changing false");

        [reopenedController setPreferenceValue:nil specifier:specifier];
        id restoredDefault = [firstController readPreferenceValue:specifier];
        KingTestRequire([restoredDefault isEqual:@YES], @"Removing a value should restore its default");

        CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)domain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)domain);

        KingTestResetSpawn();
        KingRespring(nil, (SEL)0);
        KingTestRequire(KingTestSpawnCalls == 1, @"killall success should not invoke sbreload");
        KingTestRequire(
            strcmp(KingTestSpawnPaths[0], "/test-random-jbroot/usr/bin/killall") == 0,
            @"killall did not use the RootHide jbroot path"
        );
        KingTestRequire(KingTestKillArgumentsValid, @"killall arguments are not -9 SpringBoard");

        KingTestResetSpawn();
        KingTestFailuresRemaining = 1;
        KingRespring(nil, (SEL)0);
        KingTestRequire(KingTestSpawnCalls == 2, @"killall failure did not invoke sbreload fallback");
        KingTestRequire(
            strcmp(KingTestSpawnPaths[1], "/test-random-jbroot/usr/bin/sbreload") == 0,
            @"sbreload did not use the RootHide jbroot path"
        );
        KingTestRequire(KingTestSBReloadArgumentsValid, @"sbreload should not receive extra arguments");

        KingTestResetSpawn();
        KingTestFailuresRemaining = 2;
        KingRespring(nil, (SEL)0);
        KingTestRequire(KingTestSpawnCalls == 2, @"Both failed respring commands were not attempted");

        puts("PASS: preference persistence and RootHide killall/sbreload respring tests");
    }
    return 0;
}
