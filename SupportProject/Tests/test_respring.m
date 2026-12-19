#import <Foundation/Foundation.h>
#import <errno.h>
#import <spawn.h>
#import <stdio.h>
#import <string.h>
#import <sys/wait.h>
#import <unistd.h>

@interface AVPRootListController : NSObject
- (void)respring;
@end

@implementation AVPRootListController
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
    int index = KingTestSpawnCalls++;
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

#include "../SupportV3.m"

static void KingTestRequire(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
        exit(1);
    }
}

int main(void) {
    @autoreleasepool {
        KingInstallHooksIfControllerLoaded();
        KingTestRequire(KingHooksInstalled, @"The respring method was not hooked");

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
        puts("PASS: RootHide killall/sbreload respring tests");
    }
    return 0;
}
