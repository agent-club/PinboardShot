import AppKit
import SwiftUI

enum QuickCaptureOverlaySettings {
    static let enabledDefaultsKey = "quickCaptureOverlayEnabled"

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: enabledDefaultsKey) != nil else { return true }
        return defaults.bool(forKey: enabledDefaultsKey)
    }
}

@MainActor
enum ImageFileExporter {
    static func save(_ image: NSImage, suggestedName: String? = nil, pngData: Data? = nil) throws -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = PinImageSaveFormat.allowedContentTypes
        panel.allowsOtherFileTypes = false
        panel.nameFieldStringValue = suggestedName ?? defaultFilename()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        let format = PinImageSaveFormat.format(for: url)
        try format.write(image, to: url, pngData: pngData)
        return true
    }

    private static func defaultFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "PinboardShot-\(formatter.string(from: Date())).png"
    }
}

struct QuickCaptureOverlayActions {
    let copy: () -> Void
    let save: () -> Void
    let annotate: () -> Void
    let pin: () -> Void
    let dismiss: () -> Void
    var tools: (() -> Void)? = nil
    var recognizeQR: (() -> Void)? = nil
}

@MainActor
final class CaptureResultOverlayController {
    private var windowController: NSWindowController?
    private var dismissTask: Task<Void, Never>?

    func show(image: NSImage, actions: QuickCaptureOverlayActions) {
        dismiss()

        let view = QuickCaptureOverlayView(image: image, actions: actions)
        let hostingController = NSHostingController(rootView: view)
        hostingController.sizingOptions = []
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 360, height: 112),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.contentViewController = hostingController
        // Attaching an unlaid-out hosting controller can reset the panel to zero size.
        // Restore the fixed card size before calculating its bottom-right origin.
        panel.setContentSize(NSSize(width: 360, height: 112))

        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        if let visibleFrame = screen?.visibleFrame {
            let magneticSettings = MagneticDesktopSettings()
            let magneticBoxInset: CGFloat = magneticSettings.isEnabled && !magneticSettings.isCollapsed && HistorySettings.isEnabled()
                && screen === NSScreen.screens.first ? MagneticDesktopGeometry.boxSize.height + 20 : 0
            panel.setFrameOrigin(
                CGPoint(
                    x: visibleFrame.maxX - panel.frame.width - 20,
                    y: min(visibleFrame.maxY - panel.frame.height, visibleFrame.minY + 20 + magneticBoxInset)
                )
            )
        }

        let controller = NSWindowController(window: panel)
        windowController = controller
        panel.orderFrontRegardless()

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        windowController?.close()
        windowController = nil
    }
}

private struct QuickCaptureOverlayView: View {
    let image: NSImage
    let actions: QuickCaptureOverlayActions

    var body: some View {
        HStack(spacing: 12) {
            photoPrint
                .help(L10n.text("quickOverlay.dragHelp"))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.text("quickOverlay.title"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    if let tools = actions.tools {
                        Button(action: tools) {
                            Image(systemName: "ellipsis").frame(width: 26, height: 22).contentShape(Rectangle())
                        }
                            .clickCursor()
                            .buttonStyle(.plain)
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .help(L10n.text("feature.tools.title"))
                            .accessibilityLabel(L10n.text("feature.tools.title"))
                    }
                    Button(action: actions.dismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.055), in: Circle())
                    }
                    .clickCursor()
                    .buttonStyle(.plain)
                    .help(L10n.text("common.close"))
                    .accessibilityLabel(L10n.text("common.close"))
                }

                HStack(spacing: 0) {
                    overlayButton("doc.on.doc", "pin.copy", action: actions.copy)
                    overlayButton("square.and.arrow.down", "pin.save", action: actions.save)
                    overlayButton("pencil.tip.crop.circle", "quickOverlay.annotate", action: actions.annotate)
                    if let recognizeQR = actions.recognizeQR {
                        overlayButton("qrcode.viewfinder", "feature.qr.title", action: recognizeQR)
                    }
                    Spacer(minLength: 2)
                    overlayButton("pin", "annotation.pin", action: actions.pin, isPrimary: true)
                }
                .padding(3)
                .background(Color.primary.opacity(0.045), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.primary.opacity(0.045), lineWidth: 0.5).allowsHitTesting(false) }
            }
        }
        .padding(12)
        .frame(width: 360, height: 112)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color.primary.opacity(0.095), lineWidth: 0.8)
        }
    }

    private var photoPrint: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.09), radius: 4, x: 0, y: 2)
                .rotationEffect(.degrees(-2))
                .padding(.horizontal, 3)
            DraggableCaptureImage(image: image)
                .frame(width: 104, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .padding(5)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
                }
        }
        .frame(width: 116, height: 82)
    }

    private func overlayButton(
        _ symbol: String,
        _ titleKey: String,
        action: @escaping () -> Void,
        isPrimary: Bool = false
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: isPrimary ? .semibold : .medium))
                .foregroundStyle(isPrimary ? OrbitalPalette.blue : Color.primary)
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
                .background {
                    if isPrimary {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(OrbitalPalette.blue.opacity(0.11))
                    }
                }
        }
        .clickCursor()
        .buttonStyle(.plain)
        .help(L10n.text(titleKey))
        .accessibilityLabel(L10n.text(titleKey))
    }
}

private struct DraggableCaptureImage: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> CaptureDragImageView {
        let view = CaptureDragImageView()
        // Let the fixed thumbnail fit the entire capture even when its intrinsic size is much larger.
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = image
        view.imageAlignment = .alignCenter
        view.setAccessibilityLabel(L10n.text("quickOverlay.preview"))
        return view
    }

    func updateNSView(_ nsView: CaptureDragImageView, context: Context) {
        nsView.image = image
    }
}

private final class CaptureDragImageView: NSImageView, NSDraggingSource {
    private var mouseDownPoint: CGPoint?

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let image, let mouseDownPoint else { return }
        let item = NSDraggingItem(pasteboardWriter: image)
        let size = CGSize(width: 96, height: 64)
        item.setDraggingFrame(
            CGRect(
                x: mouseDownPoint.x - size.width / 2,
                y: mouseDownPoint.y - size.height / 2,
                width: size.width,
                height: size.height
            ),
            contents: image
        )
        beginDraggingSession(with: [item], event: event, source: self)
        self.mouseDownPoint = nil
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}
