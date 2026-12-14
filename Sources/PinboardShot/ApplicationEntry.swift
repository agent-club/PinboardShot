import AppKit

// The native launcher checks macOS before loading this library or any macOS 14 frameworks.
@MainActor
@_cdecl("PinboardShotRun")
public func runPinboardShot() {
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    withExtendedLifetime(appDelegate) {
        application.run()
    }
}
