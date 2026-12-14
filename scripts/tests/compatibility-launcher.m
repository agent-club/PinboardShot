#define main PSLauncherMain
#include "../../Sources/PinboardShotLauncher/main.m"
#undef main
#import <objc/runtime.h>
#include <assert.h>

static NSBundle *fixtureBundle;
static NSOperatingSystemVersion fixtureVersion;
static NSModalResponse fixtureResponse;
static NSInteger alertCount;
static NSInteger updateCount;
static BOOL preview;
static IMP originalRunModal;

static BOOL testOpenURL(id self, SEL selector, NSURL *url) {
    assert([url.absoluteString isEqualToString:@"x-apple.systempreferences:com.apple.preferences.softwareupdate"]);
    updateCount++;
    return YES;
}

static NSModalResponse testRunModal(NSAlert *alert, SEL selector) {
    alertCount++;
    NSString *version = [NSString stringWithFormat:@"%ld.%ld.%ld", (long)fixtureVersion.majorVersion,
        (long)fixtureVersion.minorVersion, (long)fixtureVersion.patchVersion];
    if (![alert.informativeText containsString:version]) {
        fprintf(stderr, "Unexpected compatibility alert: %s / %s\n", alert.messageText.UTF8String, alert.informativeText.UTF8String);
        abort();
    }
    assert([alert.informativeText containsString:@"14.0"]);
    assert(alert.buttons.count == 2);
    assert(![alert.messageText isEqualToString:@"compatibility.title"]);
    NSString *path = [[fixtureBundle privateFrameworksURL] URLByAppendingPathComponent:@"libPinboardShotRuntime.dylib"].path;
    // Exercise the production version gate and prove this branch never loads application code.
    assert(dlopen(path.fileSystemRepresentation, RTLD_LAZY | RTLD_NOLOAD) == NULL);
    if (preview) {
        return ((NSModalResponse (*)(id, SEL))originalRunModal)(alert, selector);
    }
    return fixtureResponse;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        assert(argc >= 2);
        fixtureBundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        assert(fixtureBundle != nil);
        preview = argc == 3 && strcmp(argv[2], "--preview") == 0;
        Method modalMethod = class_getInstanceMethod([NSAlert class], @selector(runModal));
        originalRunModal = method_setImplementation(modalMethod, (IMP)testRunModal);
        Method openMethod = class_getInstanceMethod([NSWorkspace class], @selector(openURL:));
        IMP originalOpen = method_setImplementation(openMethod, (IMP)testOpenURL);
        if (preview) {
            fixtureVersion = (NSOperatingSystemVersion){13, 6, 7};
            assert(PSLaunch(fixtureBundle, fixtureVersion) == EXIT_SUCCESS);
        } else {
            for (NSString *language in @[@"zh-Hans", @"zh-Hant", @"en"]) {
                [[NSUserDefaults standardUserDefaults] setVolatileDomain:@{@"appLanguage": language} forName:NSArgumentDomain];
                for (NSInteger major = 11; major <= 13; major++) {
                    fixtureVersion = (NSOperatingSystemVersion){major, 6, 7};
                    for (NSNumber *response in @[@(NSAlertFirstButtonReturn), @(NSAlertSecondButtonReturn)]) {
                        fixtureResponse = response.integerValue;
                        assert(PSLaunch(fixtureBundle, fixtureVersion) == EXIT_SUCCESS);
                    }
                }
            }
            assert(alertCount == 18);
            assert(updateCount == 9);
            puts("PASS: 18 native launcher cases; unsupported systems never load the runtime; exit and Software Update actions verified.");
        }
        method_setImplementation(modalMethod, originalRunModal);
        method_setImplementation(openMethod, originalOpen);
    }
    return EXIT_SUCCESS;
}
