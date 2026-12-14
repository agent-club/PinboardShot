#import <AppKit/AppKit.h>
#import <dlfcn.h>

static NSBundle *PSLocalizationBundle(NSBundle *bundle) {
    NSString *language = [[NSUserDefaults standardUserDefaults] stringForKey:@"appLanguage"];
    if ([@[@"zh-Hans", @"zh-Hant", @"en"] containsObject:language]) {
        NSString *path = [bundle pathForResource:language ofType:@"lproj"];
        if (path != nil) {
            return [NSBundle bundleWithPath:path];
        }
    }
    return bundle;
}

static NSAlert *PSCompatibilityAlert(NSBundle *bundle, NSString *current, NSString *required) {
    NSBundle *localization = PSLocalizationBundle(bundle);
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [localization localizedStringForKey:@"compatibility.title" value:nil table:nil];
    NSString *format = [localization localizedStringForKey:@"compatibility.message" value:nil table:nil];
    alert.informativeText = [NSString stringWithFormat:format, current, required];
    [alert addButtonWithTitle:[localization localizedStringForKey:@"compatibility.quit" value:nil table:nil]];
    [alert addButtonWithTitle:[localization localizedStringForKey:@"compatibility.update" value:nil table:nil]];
    return alert;
}

static void PSPresentAlert(NSAlert *alert) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertSecondButtonReturn) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:
            @"x-apple.systempreferences:com.apple.preferences.softwareupdate"]];
    }
}

static int PSRuntimeLoadFailed(NSBundle *bundle) {
    NSBundle *localization = PSLocalizationBundle(bundle);
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleCritical;
    alert.messageText = [localization localizedStringForKey:@"compatibility.loadFailed.title" value:nil table:nil];
    alert.informativeText = [localization localizedStringForKey:@"compatibility.loadFailed.message" value:nil table:nil];
    [alert addButtonWithTitle:[localization localizedStringForKey:@"compatibility.quit" value:nil table:nil]];
    PSPresentAlert(alert);
    return EXIT_FAILURE;
}

static int PSLaunch(NSBundle *bundle, NSOperatingSystemVersion version) {
    NSString *required = [bundle objectForInfoDictionaryKey:@"PinboardShotMinimumSystemVersion"];
    if (required == nil) {
        return PSRuntimeLoadFailed(bundle);
    }
    NSString *current = [NSString stringWithFormat:@"%ld.%ld.%ld",
        (long)version.majorVersion, (long)version.minorVersion, (long)version.patchVersion];
    if ([current compare:required options:NSNumericSearch] == NSOrderedAscending) {
        PSPresentAlert(PSCompatibilityAlert(bundle, current, required));
        return EXIT_SUCCESS;
    }

    // dlopen is deliberately after the version gate: linking the Swift runtime here would
    // let dyld reject an older system before our explanation can be displayed.
    NSURL *runtime = [[bundle privateFrameworksURL] URLByAppendingPathComponent:@"libPinboardShotRuntime.dylib"];
    void *handle = dlopen(runtime.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    if (handle == NULL) {
        return PSRuntimeLoadFailed(bundle);
    }
    void (*runApplication)(void) = (void (*)(void))dlsym(handle, "PinboardShotRun");
    if (runApplication == NULL) {
        return PSRuntimeLoadFailed(bundle);
    }
    runApplication();
    return EXIT_SUCCESS;
}

int main(void) {
    @autoreleasepool {
        return PSLaunch([NSBundle mainBundle], [NSProcessInfo processInfo].operatingSystemVersion);
    }
}
