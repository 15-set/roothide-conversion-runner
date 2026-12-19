#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import <os/lock.h>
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

static BOOL KingHooksInstalled = NO;
static os_unfair_lock KingHookLock = OS_UNFAIR_LOCK_INIT;

typedef void (*KingVoidIMP)(id, SEL);
static KingVoidIMP KingOriginalRespring;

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
    os_unfair_lock_lock(&KingHookLock);
    if (KingHooksInstalled) {
        os_unfair_lock_unlock(&KingHookLock);
        return;
    }

    Class controller = objc_getClass("AVPRootListController");
    Method respringMethod = controller == Nil ? NULL : class_getInstanceMethod(controller, @selector(respring));
    if (controller != Nil && respringMethod != NULL) {
        MSHookMessageEx(controller, @selector(respring), (IMP)KingRespring, (IMP *)&KingOriginalRespring);
        KingHooksInstalled = YES;
        NSLog(@"[AutoVPNKingSupport] Installed RootHide respring hook");
    }
    os_unfair_lock_unlock(&KingHookLock);
}

static void KingImageAdded(const struct mach_header *header, intptr_t slide) {
    (void)header;
    (void)slide;
    KingInstallHooksIfControllerLoaded();
}

static void KingQueueHookRetries(void) {
    for (NSUInteger index = 0; index < 20; index++) {
        int64_t delay = (int64_t)(index * NSEC_PER_SEC / 4);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
            KingInstallHooksIfControllerLoaded();
        });
    }
}

__attribute__((constructor)) static void KingSupportInitialize(void) {
    _dyld_register_func_for_add_image(KingImageAdded);
    [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification
                                                      object:nil
                                                       queue:nil
                                                  usingBlock:^(NSNotification *notification) {
        (void)notification;
        KingInstallHooksIfControllerLoaded();
    }];
    KingQueueHookRetries();
}
