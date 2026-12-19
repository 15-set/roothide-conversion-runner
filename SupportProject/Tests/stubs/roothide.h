#include <stdio.h>

static char KingTestJBRootPath[1024];

static const char *jbroot(const char *path) {
    snprintf(KingTestJBRootPath, sizeof(KingTestJBRootPath), "/test-random-jbroot%s", path);
    return KingTestJBRootPath;
}
