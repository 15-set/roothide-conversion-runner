#import <objc/runtime.h>

static void MSHookMessageEx(Class targetClass, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(targetClass, selector);
    if (method == NULL) {
        return;
    }
    if (original != NULL) {
        *original = method_getImplementation(method);
    }
    method_setImplementation(method, replacement);
}
