#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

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
        puts("PASS: false/true persistence, controller reopen, default fallback, and setter hook");
    }
    return 0;
}
