import AppKit
import SwiftUI

struct MagneticDesktopPreferences: View {
    @AppStorage(MagneticDesktopSettings.enabledKey) private var enabled = false
    @AppStorage(MagneticDesktopSettings.maximumVisibleKey) private var maximumVisible = MagneticDesktopSettings.defaultMaximumVisible
    @AppStorage(HistorySettings.enabledDefaultsKey) private var historyEnabled = true
    @AppStorage(MagneticDesktopSettings.animationStyleKey) private var animationStyle = MagneticAnimationStyle.full
    @AppStorage(MagneticDesktopSettings.reduceMotionKey) private var motionReduced = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var samplePinned = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sample
            PreferencesGroup {
                HStack {
                    Text(L10n.text("magnetic.enabled"))
                    Spacer()
                    Toggle(L10n.text("magnetic.enabled"), isOn: $enabled)
                        .labelsHidden().toggleStyle(.switch).clickCursor()
                }
                if !historyEnabled {
                    Label(L10n.text("magnetic.needsHistory"), systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                HStack {
                    Text(L10n.text("magnetic.maximumLabel"))
                    Spacer()
                    Text(L10n.text("magnetic.maximumCount", maximumVisible)).monospacedDigit()
                    Stepper(L10n.text("magnetic.maximum", maximumVisible), value: $maximumVisible,
                            in: MagneticDesktopSettings.supportedLimits)
                        .labelsHidden()
                }
                .disabled(!enabled)
                Text(L10n.text("magnetic.help"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            PreferencesGroup {
                HStack(spacing: 16) {
                    Text(L10n.text("magnetic.animationStyle"))
                    Spacer(minLength: 0)
                    Picker(L10n.text("magnetic.animationStyle"), selection: $animationStyle) {
                        ForEach(MagneticAnimationStyle.allCases, id: \.self) { style in
                            Text(L10n.text("magnetic.animationStyle.\(style.rawValue)")).tag(style)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 330)
                    .disabled(!enabled)
                }
                Text(L10n.text("magnetic.animationStyle.\(animationStyle.rawValue).help"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                HStack {
                    Text(L10n.text("magnetic.reduceMotion"))
                    Spacer()
                    Toggle(L10n.text("magnetic.reduceMotion"), isOn: $motionReduced)
                        .labelsHidden().toggleStyle(.switch).clickCursor().disabled(!enabled)
                }
                Text(L10n.text(systemReduceMotion ? "magnetic.reduceMotion.system" : "magnetic.reduceMotion.help"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sample: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text(samplePinned ? "magnetic.demoReturn" : "magnetic.demoExtract"))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    let animation: Animation? = motionReduced || systemReduceMotion ? nil : .linear(duration: 0.48)
                    withAnimation(animation) { samplePinned.toggle() }
                } label: {
                    Label(L10n.text("magnetic.tryMotion"), systemImage: "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 27)
                        .foregroundStyle(Color(white: 0.16))
                        .background(.white.opacity(0.94), in: Capsule())
                }
                .buttonStyle(.plain).clickCursor()
            }
            .padding(.leading, 20)
            Spacer(minLength: 8)
            MagneticMotionSample(style: animationStyle, progress: samplePinned ? 1 : 0)
                .frame(width: 206, height: 116).accessibilityHidden(true)
        }
        .frame(minHeight: 116)
        .background {
            CaptureLandscape()
                .overlay(LinearGradient(colors: [Color.black.opacity(0.45), .clear],
                                        startPoint: .leading, endPoint: .trailing))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The demo uses only the folded handle artwork. It never changes the user's pins or opens their history.
private struct MagneticMotionSample: View, Animatable {
    let style: MagneticAnimationStyle
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let t = style == .full ? progress * progress * (3 - 2 * progress) : style.progress(progress)
        let position = style.point(from: CGPoint(x: 148, y: 58), to: CGPoint(x: 72, y: 58), progress: t)
        ZStack(alignment: .topLeading) {
            ForEach([2, 1, 0], id: \.self) { index in
                if let image = NSImage(named: MagneticFoldedView.artworkNames[index]) {
                    let active = index == 0
                    let side: CGFloat = index == 1 ? -1 : 1
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: active ? 58 + 40 * t : 48, height: active ? 40 + 30 * t : 32)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .padding(2).background(.white, in: RoundedRectangle(cornerRadius: 7))
                        .shadow(color: .black.opacity(0.24), radius: 5, y: 3)
                        .rotationEffect(.degrees(active ? (style == .arc ? -10 * sin(Double(t) * .pi) : 0) : Double(side) * 7))
                        .scaleEffect(active && style == .full ? 1 - sin(t * .pi) * 0.14 : 1)
                        .position(active ? position : CGPoint(x: 162, y: 58 + side * 31))
                }
            }
        }
        .frame(width: 206, height: 116)
    }
}

enum MagneticFlightDirection { case outward, inward }

@MainActor
final class MagneticCardMotion: ObservableObject {
    @Published var progress: CGFloat = 1
    @Published var isHovered = false
    @Published var direction: MagneticFlightDirection = .outward
    @Published var style: MagneticAnimationStyle = .full
    func begin(_ direction: MagneticFlightDirection) { self.direction = direction; progress = 0 }
    func finish() { progress = 1 }
}

struct MagneticFanLeaf: Identifiable {
    let id: Int
    let image: NSImage
    let frame: CGRect
}

@MainActor
final class MagneticFanMotion: ObservableObject {
    @Published var progress: CGFloat = 0
    var leaves: [MagneticFanLeaf] = []
}

private func smoothRamp(_ progress: CGFloat) -> CGFloat {
    let t = min(1, max(0, progress))
    return t * t * (3 - 2 * t)
}

@MainActor
final class MagneticDockMotionView: NSView {
    private let start: CGFloat
    private let end: CGFloat
    private let duration: TimeInterval
    private var startedAt: CFTimeInterval = 0

    var progress: CGFloat {
        let elapsed = min(1, max(0, (CACurrentMediaTime() - startedAt) / duration))
        return start + (end - start) * CGFloat(elapsed)
    }

    convenience init(leaves: [MagneticFanLeaf], screen: CGRect, pivot: CGPoint,
                     start: CGFloat, end: CGFloat, duration: TimeInterval) {
        let frames = leaves.map { leaf in
            (start: CGRect(x: pivot.x - leaf.frame.width * 0.01, y: pivot.y - leaf.frame.height * 0.01,
                           width: leaf.frame.width * 0.02, height: leaf.frame.height * 0.02), end: leaf.frame)
        }
        self.init(leaves: leaves, screen: screen, frames: frames, start: start, end: end,
                  duration: duration, fades: true)
    }

    init(leaves: [MagneticFanLeaf], screen: CGRect, frames: [(start: CGRect, end: CGRect)],
         start: CGFloat = 0, end: CGFloat = 1, duration: TimeInterval, fades: Bool = false) {
        self.start = start
        self.end = end
        self.duration = duration
        super.init(frame: CGRect(origin: .zero, size: screen.size))
        wantsLayer = true
        let root = CALayer()
        root.frame = bounds
        layer = root

        // Cache each card once; the compositor interpolates these poses without main-thread redraws.
        let samples = (0...48).map { start + (end - start) * CGFloat($0) / 48 }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (leaf, frames) in zip(leaves, frames).reversed() {
            let card = CALayer()
            card.bounds = CGRect(origin: .zero, size: leaf.frame.size)
            card.contents = leaf.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            card.contentsGravity = .resize
            card.contentsScale = leaf.image.representations.first.map {
                CGFloat($0.pixelsWide) / leaf.frame.width
            } ?? 1
            // Keep each leaf on the same timeline in both directions, including mid-flight reversals.
            let order = CGFloat(leaf.id) / CGFloat(max(1, leaves.count - 1))
            let delay = fades ? 0.13 * order : 0
            let local = samples.map { min(1, max(0, ($0 - delay) / (1 - delay))) }
            let eased = local.map(smoothRamp)
            let positions = eased.map { NSValue(point: CGPoint(
                x: frames.start.midX + (frames.end.midX - frames.start.midX) * $0 - screen.minX,
                y: frames.start.midY + (frames.end.midY - frames.start.midY) * $0 - screen.minY)) }
            let transforms = eased.map { t in
                let scale = CATransform3DMakeScale(
                    (frames.start.width + (frames.end.width - frames.start.width) * t) / leaf.frame.width,
                    (frames.start.height + (frames.end.height - frames.start.height) * t) / leaf.frame.height, 1)
                let tilt = fades ? (order - 0.5) * 0.18 * sin(.pi * t) : 0
                return NSValue(caTransform3D: CATransform3DRotate(scale, tilt, 0, 0, 1))
            }
            let opacities = local.map { fades ? Double(smoothRamp($0 / 0.28)) : 1.0 }
            card.position = positions[positions.count - 1].pointValue
            card.transform = transforms[transforms.count - 1].caTransform3DValue
            card.opacity = Float(opacities[opacities.count - 1])
            root.addSublayer(card)

            let position = CAKeyframeAnimation(keyPath: "position")
            position.values = positions
            let scale = CAKeyframeAnimation(keyPath: "transform")
            scale.values = transforms
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = opacities
            let group = CAAnimationGroup()
            group.animations = [position, scale, opacity]
            group.duration = duration
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            card.add(group, forKey: "dockShrink")
        }
        startedAt = CACurrentMediaTime()
        CATransaction.commit()
    }

    func animateHandle(_ layer: CALayer) {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = (0...48).map { index in
            let t = start + (end - start) * CGFloat(index) / 48
            // The mark stays legible until the first card has grown beyond it.
            return Double(1 - smoothRamp((t - 0.12) / 0.42))
        }
        fade.duration = duration
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "fanHandoff")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

struct MagneticFanMotionView: View {
    @ObservedObject var motion: MagneticFanMotion
    let screenFrame: CGRect
    let pivot: CGPoint
    var simple = false
    var style: MagneticAnimationStyle = .full

    var body: some View {
        Canvas { context, _ in
            let hinge = CGPoint(x: pivot.x - screenFrame.minX, y: screenFrame.maxY - pivot.y)
            for (index, leaf) in motion.leaves.enumerated().reversed() {
                if simple {
                    var drawing = context
                    drawing.opacity = Double(motion.progress)
                    drawing.draw(drawing.resolve(Image(nsImage: leaf.image)), in:
                        CGRect(x: leaf.frame.minX - screenFrame.minX, y: screenFrame.maxY - leaf.frame.maxY,
                               width: leaf.frame.width, height: leaf.frame.height))
                    continue
                }
                let delay = 0.14 * CGFloat(index) / CGFloat(max(1, motion.leaves.count - 1))
                let progress = min(1, max(0, (motion.progress - delay) / (1 - delay)))
                if style == .elastic || style == .arc {
                    let eased = style.progress(progress)
                    let end = CGPoint(x: leaf.frame.midX - screenFrame.minX, y: screenFrame.maxY - leaf.frame.midY)
                    let point = style.point(from: hinge, to: end, progress: eased)
                    let pulse = sin(progress * .pi)
                    var drawing = context
                    drawing.opacity = Double(min(1, progress * 6))
                    drawing.translateBy(x: point.x, y: point.y)
                    drawing.rotate(by: .degrees(Double(pulse) * (style == .arc ? -14 : 5)))
                    let scale = style == .elastic
                        ? 0.12 + 0.88 * eased + sin(progress * .pi * 3) * pulse * 0.08
                        : 0.12 + 0.88 * eased
                    drawing.scaleBy(x: scale, y: scale)
                    drawing.draw(drawing.resolve(Image(nsImage: leaf.image)), in:
                        CGRect(x: -leaf.frame.width / 2, y: -leaf.frame.height / 2,
                               width: leaf.frame.width, height: leaf.frame.height))
                    continue
                }
                let eased = progress * progress * (3 - 2 * progress)
                let end = CGPoint(x: leaf.frame.midX - screenFrame.minX, y: screenFrame.maxY - leaf.frame.midY)
                let dx = end.x - hinge.x, dy = end.y - hinge.y
                var endAngle = atan2(dy, dx)
                if endAngle > 0 { endAngle -= 2 * .pi }
                let angle = -.pi / 2 + (endAngle + .pi / 2) * eased
                let radius = 16 + (hypot(dx, dy) - 16) * eased
                // First turn the leaves around the shared hinge, then flatten them into the existing rail.
                let flatten = min(1, max(0, (progress - 0.62) / 0.38))
                let aligned = flatten * flatten * (3 - 2 * flatten)
                let rotation = (angle + .pi) * (1 - aligned)
                let scale = 0.08 + 0.92 * eased
                var drawing = context
                drawing.opacity = Double(min(1, progress * 7))
                drawing.translateBy(x: hinge.x + cos(angle) * radius, y: hinge.y + sin(angle) * radius)
                drawing.rotate(by: .radians(Double(rotation)))
                drawing.scaleBy(x: scale, y: scale)
                drawing.draw(drawing.resolve(Image(nsImage: leaf.image)), in:
                    CGRect(x: -leaf.frame.width / 2, y: -leaf.frame.height / 2,
                           width: leaf.frame.width, height: leaf.frame.height))
            }
        }
        .allowsHitTesting(false)
    }
}

struct MagneticFlightTrail: Identifiable {
    let id: UUID
    let start: CGPoint
    let end: CGPoint
    var progress: CGFloat
    var style: MagneticAnimationStyle = .full
}

@MainActor
final class MagneticFlightTrailState: ObservableObject {
    @Published var flights: [MagneticFlightTrail] = []
}

struct MagneticFlightTrailView: View {
    @ObservedObject var state: MagneticFlightTrailState
    let screenFrame: CGRect

    var body: some View {
        Canvas { context, _ in
            for flight in state.flights {
                for segment in 0..<12 {
                    let tail = CGFloat(segment) / 12
                    let start = max(0, flight.progress - 0.18 * (1 - tail))
                    let end = max(0, flight.progress - 0.18 * (1 - tail - 1 / 12))
                    func point(_ progress: CGFloat) -> CGPoint {
                        let point = flight.style.point(from: flight.start, to: flight.end, progress: progress)
                        return CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
                    }
                    var path = Path()
                    path.move(to: point(start)); path.addLine(to: point(end))
                    let opacity = tail * min(1, (1 - flight.progress) * 6)
                    context.stroke(path, with: .color(.cyan.opacity(Double(opacity) * 0.55)),
                                   style: StrokeStyle(lineWidth: 3 + tail * 6, lineCap: .round))
                    context.stroke(path, with: .color(.white.opacity(Double(opacity))),
                                   style: StrokeStyle(lineWidth: 1 + tail, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct MagneticCardView: View {
    let image: NSImage
    let item: HistoryItem
    let isExpanded: Bool
    var isFocused: Bool = false
    var isPreview = false
    var fanAngle: Double = 0
    let onExtract: () -> Void
    let onReturn: () -> Void
    let onReturnAll: () -> Void
    @ObservedObject var motion: MagneticCardMotion
    let onCopy: () -> Void
    let onPin: () -> Void
    let onEdit: () -> Void
    let onDrag: (CGPoint, Bool, TimeInterval) -> Void

    private var flightScale: CGFloat {
        let pulse = sin(motion.progress * .pi)
        switch motion.style {
        case .elastic: return 1 - abs(sin(motion.progress * .pi * 2.5)) * pulse * 0.045
        case .arc: return 1 - pulse * 0.12
        case .full, .simple: return 1
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let highlighted = !isPreview && (isFocused || motion.isHovered)
            VStack(spacing: 0) {
                if isExpanded {
                    HStack(spacing: 10) {
                        Button(action: onEdit) { Label(L10n.text("magnetic.edit"), systemImage: "pencil") }.clickCursor()
                        Spacer(minLength: 4)
                        Button(action: onReturn) { Label(L10n.text("magnetic.return"), systemImage: "arrow.right.to.line") }.clickCursor()
                        Button(action: onReturnAll) { Image(systemName: "rectangle.stack.badge.minus") }.clickCursor()
                            .help(L10n.text("magnetic.returnAll"))
                            .accessibilityLabel(L10n.text("magnetic.returnAll"))
                    }
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                }
                imageButton
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.96), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(highlighted ? OrbitalPalette.blue : Color.primary.opacity(0.14),
                                  lineWidth: highlighted ? 2 : 0.5)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .scaleEffect(flightScale)
            .rotationEffect(.degrees(motion.style == .arc ? Double(sin(motion.progress * .pi)) * -3 : 0))
            .rotationEffect(.degrees(isExpanded ? 0 : fanAngle))
            // Leave room for the small fan rotation inside each stable native hit window.
            .padding(isExpanded || isPreview ? 3 : min(7, max(3, geometry.size.width / 18)))
            .contextMenu {
                if !isExpanded { Button(L10n.text("magnetic.extract"), action: onExtract) }
                Button(L10n.text("magnetic.edit"), action: onEdit)
                if isExpanded {
                    Button(L10n.text("magnetic.return"), action: onReturn)
                    Button(L10n.text("magnetic.returnAll"), action: onReturnAll)
                }
                Divider()
                Button(L10n.text("common.copy"), action: onCopy)
                Button(L10n.text("magnetic.openPin"), action: onPin)
            }
        }
    }

    private var imageButton: some View {
        Button(action: onExtract) {
            GeometryReader { geometry in
                let showsCaption = isPreview && geometry.size.width >= 175 && geometry.size.height >= 96
                VStack(spacing: 0) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(OrbitalPalette.nodeFill)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .bottomLeading) {
                            if !showsCaption && geometry.size.width >= 84 && geometry.size.height >= 46 {
                                Text(item.createdAt, style: .time)
                                    .monospacedDigit().font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(.black.opacity(0.58), in: Capsule()).padding(3)
                            }
                        }
                    if showsCaption {
                        HStack(spacing: 4) {
                            Text(verbatim: "\(item.pixelWidth) × \(item.pixelHeight)").monospacedDigit()
                            Spacer(minLength: 0)
                            Text(L10n.text("magnetic.quickCopy")).foregroundStyle(OrbitalPalette.blue)
                        }
                        .font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 5).frame(height: 23)
                    }
                }
                .padding(isPreview || isExpanded ? 5 : 2)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("magnetic.card", item.pixelWidth, item.pixelHeight))
        .accessibilityAction(named: Text(L10n.text("common.copy")), onCopy)
        .help(L10n.text("magnetic.cardHelp"))
    }
}

class MagneticPassiveHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class MagneticCardHostingView: MagneticPassiveHostingView<MagneticCardView> {
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?
    private var pressStart: (point: CGPoint, time: TimeInterval)?
    private var isNativeDragging = false

    private var imageArea: CGRect {
        let toolbar: CGFloat = rootView.isExpanded ? 40 : 0
        return CGRect(x: bounds.minX, y: bounds.minY + (isFlipped ? toolbar : 0),
                      width: bounds.width, height: max(0, bounds.height - toolbar))
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(imageArea, cursor: .openHand)
    }

    func handleMouseEvent(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        switch event.type {
        case .leftMouseDown:
            pressStart = nil
            isNativeDragging = false
            let local = convert(event.locationInWindow, from: nil)
            // Leave toolbar buttons to SwiftUI; only the screenshot surface owns native dragging.
            guard imageArea.contains(local) else { return false }
            pressStart = (point, event.timestamp)
            isNativeDragging = false
            return true
        case .leftMouseDragged:
            guard let start = pressStart else { return false }
            if !isNativeDragging {
                guard hypot(point.x - start.point.x, point.y - start.point.y) >= 4 else { return true }
                isNativeDragging = true
                NSCursor.closedHand.set()
                rootView.onDrag(start.point, false, start.time)
            }
            // Use the event's own screen position and time: callback delays and a moving window
            // must not turn a fast release into a zero-speed SwiftUI gesture.
            rootView.onDrag(point, false, event.timestamp)
            return true
        case .leftMouseUp:
            guard pressStart != nil else { return false }
            let wasDragging = isNativeDragging
            pressStart = nil
            isNativeDragging = false
            window.invalidateCursorRects(for: self)
            (imageArea.contains(convert(event.locationInWindow, from: nil)) ? NSCursor.openHand : .arrow).set()
            if wasDragging { rootView.onDrag(point, true, event.timestamp) }
            else if !rootView.isExpanded && event.modifierFlags.contains(.option) { rootView.onCopy() }
            else { rootView.onExtract() }
            return true
        default:
            return false
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        // Nonactivating panels need tracking even while another application is frontmost.
        let area = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .inVisibleRect, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
    override func mouseMoved(with event: NSEvent) { onHoverChanged?(true) }
}

private enum BoxLayout {
    static let size = MagneticDesktopGeometry.boxSize
    static let inset: CGFloat = 9
    static let headerHeight: CGFloat = 20
    static let spacing: CGFloat = 6
    static let preview = CGRect(x: inset, y: inset + headerHeight + spacing,
                                width: size.width - 2 * inset, height: size.height - 2 * inset - headerHeight - spacing)
    static let gripWidth: CGFloat = 16
    static let returnWidth: CGFloat = 24
    static let headerInset: CGFloat = 3
    static let headerGap: CGFloat = 5
    static let dividerWidth: CGFloat = 1
    static let returnButton = CGRect(x: size.width - inset - headerInset - gripWidth - 2 * headerGap - dividerWidth - returnWidth,
                                     y: inset, width: returnWidth, height: headerHeight)
}

enum MagneticBoxSide { case browse, collapse }

@MainActor
final class MagneticBoxMotion: ObservableObject {
    @Published var progress: CGFloat = 1
    @Published private(set) var hoveredSide: MagneticBoxSide?
    private(set) var focus: MagneticBoxSide = .browse

    func hover(_ side: MagneticBoxSide?, animated: Bool) {
        guard side != hoveredSide else { return }
        // Keep the lens on its last side during fade-out. Direct entry from the right starts there.
        let crossing = hoveredSide != nil && side != nil
        withAnimation(animated && crossing ? .smooth(duration: 0.19) : nil) {
            if let side { focus = side }
            hoveredSide = side
        }
    }
}

struct MagneticBoxView: View {
    let images: [NSImage]
    let count: Int
    let desktopCount: Int
    @ObservedObject var motion: MagneticBoxMotion
    let onReturnAll: () -> Void
    let onOpen: () -> Void
    let onCollapse: () -> Void
    var isBrowsing = false
    var motionReduced = false
    var decorativeEffects = true
    var animationStyle: MagneticAnimationStyle = .full

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    private var revealed: Bool { motion.hoveredSide != nil }
    private var animatesPhotos: Bool { decorativeEffects && !reduceMotion && !motionReduced }
    private var spread: Bool { revealed && animatesPhotos }
    private var revealAnimation: Animation? {
        reduceMotion || motionReduced ? nil : .easeOut(duration: revealed ? 0.17 : 0.14)
    }
    private var brand: Color { dark ? Color(red: 0.67, green: 0.66, blue: 1) : OrbitalPalette.blue }

    var body: some View {
        VStack(spacing: BoxLayout.spacing) {
            header
            ZStack {
                previewStack
                    .offset(x: animationStyle == .full ? sin(motion.progress * .pi * 8) * 2 * (1 - motion.progress) : 0,
                            y: -sin(motion.progress * .pi) * (animationStyle == .elastic ? 5 : 2))
                    .rotationEffect(.degrees(Double(sin(motion.progress * .pi * (animationStyle == .arc ? 2 : 6))
                        * 2 * (1 - motion.progress))))
                    .scaleEffect(1 + sin(motion.progress * .pi) * (animationStyle == .elastic ? 0.035 : 0.015))
                glass
                    .opacity(revealed ? 1 : 0)
                    .animation(revealAnimation, value: revealed)
            }
            .frame(width: BoxLayout.preview.width, height: BoxLayout.preview.height)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityRepresentation {
                Button(L10n.text(isBrowsing ? "common.close" : "magnetic.browseBox"), action: onOpen)
                Button(L10n.text("magnetic.collapse"), action: onCollapse)
            }
        }
        .padding(BoxLayout.inset)
        .frame(width: BoxLayout.size.width, height: BoxLayout.size.height)
        .foregroundStyle(OrbitalPalette.text)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(dark ? Color(red: 0.15, green: 0.16, blue: 0.21) : .white)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(dark ? 0.16 : 0.08), lineWidth: 0.6)
                }
        }
    }

    private var header: some View {
        HStack(spacing: BoxLayout.headerGap) {
            Button(action: onOpen) {
                HStack(spacing: 5) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 12)).foregroundStyle(brand)
                    Text(L10n.text("magnetic.box")).fontWeight(.semibold).lineLimit(1)
                    Text(verbatim: String(count)).font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit().padding(.horizontal, 5).frame(height: 16)
                        .foregroundStyle(brand).background(brand.opacity(0.12), in: Capsule()).fixedSize()
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("magnetic.boxCount", count))
            .help(L10n.text("magnetic.boxHelp"))
            if desktopCount > 0 {
                Button(action: onReturnAll) {
                    Image(systemName: "rectangle.stack.badge.minus").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: BoxLayout.returnWidth, height: BoxLayout.headerHeight).contentShape(Rectangle())
                }
                .help(L10n.text("magnetic.returnAll"))
                .accessibilityLabel(L10n.text("magnetic.returnAll"))
                Rectangle().fill(Color.primary.opacity(0.12)).frame(width: BoxLayout.dividerWidth, height: 10)
            }
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                .frame(width: BoxLayout.gripWidth).accessibilityHidden(true)
        }
        .buttonStyle(.plain).font(.system(size: 11))
        .padding(.horizontal, BoxLayout.headerInset).frame(height: BoxLayout.headerHeight)
    }

    private var previewStack: some View {
        let photos = images.prefix(3)
        return ZStack {
            LinearGradient(colors: [OrbitalPalette.blue.opacity(0.1), OrbitalPalette.cyan.opacity(0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if photos.isEmpty {
                Image(systemName: "photo.on.rectangle").font(.title2).foregroundStyle(.secondary)
            }
            ForEach(photos.indices.reversed(), id: \.self) { index in
                let side: CGFloat = index == 0 ? 0 : (index == 1 ? -1 : 1)
                Image(nsImage: photos[index]).resizable().scaledToFill()
                    .frame(width: 82, height: 55).clipShape(RoundedRectangle(cornerRadius: 5)).padding(2.25)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7))
                    .shadow(color: .black.opacity(dark ? 0.32 : 0.16), radius: 3, y: 1.8)
                    .rotationEffect(.degrees(Double(side) * (spread ? 11 : 9)))
                    .offset(x: side * (spread ? 31 : 27), y: index == 0 ? -1.5 : 2)
            }
        }
        .scaleEffect(spread ? 1.15 : 1)
        .saturation(revealed ? 1.46 : 1)
        .blur(radius: revealed && !reduceTransparency ? 5.6 : 0)
        // Composite the thumbnail layers together, leaving the moving lens and text sharp.
        .drawingGroup()
        .animation(revealAnimation, value: revealed)
    }

    private var glass: some View {
        let mist = Color(red: 0.92, green: 0.94, blue: 1)
        let shade = Color(red: 0.07, green: 0.09, blue: 0.17)
        let colors = dark ? [shade.opacity(0.52), shade.opacity(0.64)] :
            [Color.white.opacity(0.24), mist.opacity(0.42), mist.opacity(0.69), mist.opacity(0.53)]
        return ZStack {
            if reduceTransparency {
                dark ? shade : mist
            } else {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            }
            lens
                .offset(x: (motion.focus == .browse ? -1 : 1) * BoxLayout.preview.width / 4)
                .animation(nil, value: revealed)
            HStack(spacing: 0) {
                actionLabel(.browse)
                actionLabel(.collapse)
            }
            .animation(nil, value: revealed)
            .offset(y: !revealed && animatesPhotos ? 4 : 0)
            .animation(revealAnimation, value: revealed)
        }
    }

    private var lens: some View {
        let shape = RoundedRectangle(cornerRadius: 9.5, style: .continuous)
        let colors = dark
            ? [Color(red: 0.73, green: 0.81, blue: 1).opacity(0.36),
               Color(red: 0.60, green: 0.60, blue: 1).opacity(0.22),
               Color(red: 0.75, green: 0.80, blue: 1).opacity(0.13)]
            : [Color.white.opacity(0.75), Color.white.opacity(0.33),
               Color(red: 0.9, green: 0.92, blue: 1).opacity(0.46)]
        let rim = LinearGradient(colors: [0.97, 0.24, 0.08, 0.74].map { Color.white.opacity($0) },
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(.white.opacity(dark ? 0.23 : 0.42), lineWidth: 2.5)
                .blur(radius: 2.2).clipShape(shape).drawingGroup())
            .overlay {
                RadialGradient(colors: [.white.opacity(dark ? 0.23 : 0.52), .clear],
                               center: UnitPoint(x: motion.focus == .browse ? 0.14 : 0.84, y: -0.08),
                               startRadius: 0, endRadius: 34)
                    .clipShape(shape)
            }
            .overlay(shape.strokeBorder(rim, lineWidth: 0.85))
            .shadow(color: Color.indigo.opacity(dark ? 0.32 : 0.15), radius: 3, y: 1.3)
            .frame(width: BoxLayout.preview.width / 2 - 5, height: BoxLayout.preview.height - 8)
    }

    private func actionLabel(_ side: MagneticBoxSide) -> some View {
        let active = motion.focus == side
        let accent = dark ? Color.white : Color(red: 0.24, green: 0.22, blue: 0.74)
        let neutral = dark ? Color(red: 0.89, green: 0.92, blue: 0.98) : Color(red: 0.16, green: 0.19, blue: 0.28)
        return VStack(spacing: 5) {
            Image(systemName: side == .browse ? "square.grid.2x2.fill" : "arrow.right.to.line")
                .font(.system(size: side == .browse ? 18 : 19, weight: side == .browse ? .regular : .semibold))
                .frame(width: 24, height: 23)
                .scaleEffect(active || !animatesPhotos ? 1 : 0.96)
            Text(L10n.text(side == .browse ? "magnetic.browseBox" : "magnetic.collapseBox"))
                .font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(active ? accent : neutral)
        .frame(width: BoxLayout.preview.width / 2)
    }
}

final class MagneticBoxHostingView: MagneticPassiveHostingView<MagneticBoxView> {
    private enum Target: Equatable {
        case header, returnAll, preview(MagneticBoxSide)
    }

    var onMove: ((CGPoint) -> Void)?
    private var pressStart: (point: CGPoint, origin: CGPoint, target: Target)?
    private var tracking: NSTrackingArea?
    private(set) var isDragging = false

    private func target(at location: CGPoint) -> Target? {
        var point = convert(location, from: nil)
        guard bounds.contains(point) else { return nil }
        if !isFlipped { point.y = bounds.maxY - point.y }
        if BoxLayout.preview.contains(point) {
            return .preview(point.x < BoxLayout.preview.midX ? .browse : .collapse)
        }
        if rootView.desktopCount > 0, BoxLayout.returnButton.contains(point) { return .returnAll }
        return .header
    }

    private func updateHover(_ target: Target?) {
        let side: MagneticBoxSide?
        if case .preview(let action) = target { side = action } else { side = nil }
        guard side != rootView.motion.hoveredSide else { return }
        let animated = rootView.decorativeEffects && !rootView.motionReduced &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        rootView.motion.hover(side, animated: animated)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return }
        // Track the whole nonactivating panel so crossing the middle never emits an exit.
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        if !isDragging { updateHover(target(at: event.locationInWindow)) }
    }

    override func mouseExited(with event: NSEvent) { updateHover(nil) }

    func cancelDrag() {
        pressStart = nil
        isDragging = false
        updateHover(nil)
    }

    func handleMouseEvent(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        switch event.type {
        case .mouseMoved:
            if !isDragging { updateHover(target(at: event.locationInWindow)) }
            return false
        case .leftMouseDown:
            guard let target = target(at: event.locationInWindow) else { return false }
            isDragging = false
            pressStart = (point, window.frame.origin, target)
            updateHover(target)
            return true
        case .leftMouseDragged:
            guard let start = pressStart else { return false }
            guard start.target != .returnAll else { return true }
            guard isDragging || hypot(point.x - start.point.x, point.y - start.point.y) >= 4 else { return true }
            if !isDragging {
                isDragging = true
                updateHover(nil)
                NSCursor.closedHand.set()
            }
            onMove?(CGPoint(x: start.origin.x + point.x - start.point.x,
                            y: start.origin.y + point.y - start.point.y))
            return true
        case .leftMouseUp:
            guard let start = pressStart else { return false }
            let moved = isDragging
            if moved {
                onMove?(CGPoint(x: start.origin.x + point.x - start.point.x,
                                y: start.origin.y + point.y - start.point.y))
            }
            pressStart = nil
            isDragging = false
            let end = target(at: window.convertPoint(fromScreen: point))
            updateHover(end)
            if moved {
                window.invalidateCursorRects(for: self)
                (end == .header ? NSCursor.openHand : end == nil ? .arrow : .pointingHand).set()
            }
            guard !moved, start.target == end else { return true }
            switch start.target {
            case .header, .preview(.browse): rootView.onOpen()
            case .preview(.collapse): rootView.onCollapse()
            case .returnAll: rootView.onReturnAll()
            }
            return true
        default:
            return false
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
        addCursorRect(BoxLayout.preview, cursor: .pointingHand)
        if rootView.desktopCount > 0 { addCursorRect(BoxLayout.returnButton, cursor: .pointingHand) }
    }
}

@MainActor
struct MagneticCapsuleBubbles: View {
    let capsuleFrame: CGRect
    let viewport: CGRect
    let edge: MagneticDockEdge

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { timeline in
            Canvas { context, _ in
                let inwardAngle: CGFloat
                switch edge {
                case .right: inwardAngle = .pi
                case .left: inwardAngle = 0
                case .top: inwardAngle = .pi / 2
                case .bottom: inwardAngle = -.pi / 2
                }
                let capsuleCenter = CGPoint(x: capsuleFrame.midX - viewport.minX, y: viewport.maxY - capsuleFrame.midY)
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.6) / 3.6
                // Three tiny, staggered rings stay sparse and fade continuously rather than flashing.
                for index in 0..<3 {
                    let progress = CGFloat((phase + Double(index) / 3).truncatingRemainder(dividingBy: 1))
                    // Spread emitters around the exposed perimeter; the screen-facing rim stays clear.
                    let angle = inwardAngle + CGFloat(index - 1) * .pi * 0.44
                    let normal = CGPoint(x: cos(angle), y: sin(angle))
                    let origin = CGPoint(x: capsuleCenter.x + normal.x * (capsuleFrame.width / 2 - 2),
                                         y: capsuleCenter.y + normal.y * (capsuleFrame.height / 2 - 2))
                    let distance = 4 + 22 * progress
                    let drift = sin(progress * .pi * 2 + CGFloat(index)) * 2 + CGFloat(index - 1) * 3
                    let radius = 1.6 + sin(progress * .pi) * 0.8
                    let opacity = Double(sin(progress * .pi)) * 0.24
                    let center = CGPoint(x: origin.x + normal.x * distance - normal.y * drift,
                                         y: origin.y + normal.y * distance + normal.x * drift)
                    let bubble = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                       width: radius * 2, height: radius * 2))
                    context.fill(bubble, with: .color(OrbitalPalette.blue.opacity(opacity * 0.12)))
                    context.stroke(bubble, with: .color(OrbitalPalette.blue.opacity(opacity)), lineWidth: 0.65)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
final class MagneticFoldedMotion: ObservableObject {
    @Published var progress: CGFloat = 0
    @Published var compactProgress: CGFloat = 0
    @Published var pull: CGFloat = 0
    @Published var dockEdge: MagneticDockEdge = .right
}

final class MagneticFoldedHostingView: MagneticPassiveHostingView<MagneticFoldedView> {
    var onDragBegan: ((CGPoint) -> Void)?
    var onDrag: ((CGPoint, Bool) -> Void)?
    var onDragCancelled: (() -> Void)?
    private var pressStart: CGPoint?
    private(set) var isDragging = false

    func cancelDrag() {
        pressStart = nil
        isDragging = false
        onDragCancelled?()
    }

    func handleMouseEvent(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        switch event.type {
        case .leftMouseDown:
            cancelDrag()
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return false }
            pressStart = point
            onDragBegan?(point)
            return true
        case .leftMouseDragged:
            guard let start = pressStart else { return false }
            // Match the tray's threshold so a small hand movement still counts as an expand click.
            guard isDragging || hypot(point.x - start.x, point.y - start.y) >= 4 else { return true }
            isDragging = true
            NSCursor.closedHand.set()
            onDrag?(point, false)
            return true
        case .leftMouseUp:
            guard pressStart != nil else { return false }
            let moved = isDragging
            if moved { onDrag?(point, true) }
            cancelDrag()
            window.invalidateCursorRects(for: self)
            (bounds.contains(convert(event.locationInWindow, from: nil)) ? NSCursor.openHand : .arrow).set()
            if !moved { rootView.onExpand() }
            return true
        default:
            return false
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }
}

// Screen coordinates keep the docked edge still even next to a screen corner.
struct MagneticTabTransition {
    let expandedFrame: CGRect
    let compactFrame: CGRect
    let start: CGFloat
    let end: CGFloat
    let duration: TimeInterval
    let startedAt = CACurrentMediaTime()

    var viewport: CGRect { expandedFrame.union(compactFrame) }

    func progress(at time: CFTimeInterval) -> CGFloat {
        let fraction = smoothRamp((time - startedAt) / duration)
        return start + (end - start) * fraction
    }

    func frame(at progress: CGFloat) -> CGRect {
        func blend(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return CGRect(x: blend(expandedFrame.minX, compactFrame.minX),
                      y: blend(expandedFrame.minY, compactFrame.minY),
                      width: blend(expandedFrame.width, compactFrame.width),
                      height: blend(expandedFrame.height, compactFrame.height))
    }
}

struct MagneticFoldedView: View {
    let count: Int
    // Outer inset, inner padding and half the icon slot on the expanded tab.
    static let markInset: CGFloat = 10 + 4 + 14
    // Fixed decorative artwork keeps the folded handle independent of captured content.
    static let artworkNames = ["MagneticFoldedMountain", "MagneticFoldedChart", "MagneticFoldedPaper"]
    @ObservedObject var motion = MagneticFoldedMotion()
    let onExpand: () -> Void
    var onHoverChanged: ((Bool) -> Void)?
    var tabTransition: MagneticTabTransition?
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: onExpand) {
            ZStack {
                if let transition = tabTransition {
                    TimelineView(.animation) { _ in
                        let progress = transition.progress(at: CACurrentMediaTime())
                        let frame = transition.frame(at: progress)
                        edgeTab(compact: progress)
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX - transition.viewport.minX,
                                      y: transition.viewport.maxY - frame.midY)
                    }
                    .accessibilityHidden(true)
                } else if motion.progress > 0 {
                    floatingStack
                        .transition(.scale(scale: 0.68).combined(with: .opacity))
                } else {
                    edgeTab(compact: motion.compactProgress)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0; onHoverChanged?($0) }
        .help(L10n.text("magnetic.expandCount", count))
        .accessibilityLabel(L10n.text("magnetic.expandCount", count))
    }

    private func edgeTab(compact: CGFloat) -> some View {
        let horizontal = motion.dockEdge.isHorizontal
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let details = 1 - smoothRamp((compact - 0.13) / 0.52)
        let highlight = tabTransition?.end == 0 ? 1 - smoothRamp(compact / 0.50) : (isHovered ? 1.0 : 0.0)
        let dark = colorScheme == .dark
        let surface = dark ? Color(red: 0.15, green: 0.16, blue: 0.22) : Color.white
        let accent = dark ? Color(red: 0.69, green: 0.72, blue: 1) : OrbitalPalette.blue
        let padding = 4 - compact
        let thickness = 28 - 10 * compact
        return layout {
            pictureMark
                .scaleEffect(1 - 0.35 * compact)
                .frame(width: thickness, height: thickness)
            if details > 0 {
                countLabel
                    .frame(width: horizontal ? 32 : 25, height: 19)
                    .opacity(details)
                    .scaleEffect(0.82 + 0.18 * details)
                    .frame(width: horizontal ? 32 * details : nil, height: horizontal ? nil : 19 * details)
                Spacer(minLength: 0)
                layout {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(Color.secondary.opacity(0.55)).frame(width: 2.5, height: 2.5)
                            .padding(1.5)
                    }
                }
                .opacity(details)
                .frame(width: horizontal ? 16.5 * details : nil, height: horizontal ? nil : 16.5 * details)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.left")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .scaleEffect(1 - 0.18 * compact)
                .rotationEffect(inwardAngle)
                .foregroundStyle(accent)
                .overlay {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .rotationEffect(inwardAngle)
                        .foregroundStyle(.white)
                        .opacity(highlight)
                }
                .frame(width: thickness, height: thickness)
                .background {
                    Circle().inset(by: 3).fill(accent.opacity(0.09))
                        .overlay(Circle().inset(by: 3).fill(OrbitalPalette.blue).opacity(highlight))
                        .opacity(1 - compact)
                }
        }
        .padding(.vertical, horizontal ? 0 : padding)
        .padding(.horizontal, horizontal ? padding : 0)
        .frame(width: horizontal ? nil : thickness, height: horizontal ? thickness : nil)
        .background {
            Capsule().fill(surface.opacity(0.95 + 0.05 * highlight))
                .shadow(color: .black.opacity(dark ? 0.28 : 0.14), radius: 1.3 - 0.6 * compact, y: 0.5)
        }
        .overlay(Capsule().strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.12), lineWidth: 0.5))
        .overlay(Capsule().strokeBorder(accent, lineWidth: 1).opacity(highlight))
        .padding(.vertical, horizontal ? 0 : 10 - 6 * compact)
        .padding(.horizontal, horizontal ? 10 - 6 * compact : 0)
        .offset(x: motion.dockEdge == .right ? -motion.pull : motion.dockEdge == .left ? motion.pull : 0,
                y: motion.dockEdge == .top ? motion.pull : motion.dockEdge == .bottom ? -motion.pull : 0)
    }

    private var inwardAngle: Angle {
        switch motion.dockEdge {
        case .left: .degrees(180)
        case .right: .zero
        case .top: .degrees(-90)
        case .bottom: .degrees(90)
        }
    }

    private var countLabel: some View {
        Text(verbatim: String(count))
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .foregroundStyle(.primary)
    }

    private var pictureMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(OrbitalPalette.cyan)
                .frame(width: 15, height: 15)
                .rotationEffect(.degrees(-12))
                .offset(x: -1.5, y: -1.5)
            Image(systemName: "photo.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 12)
                .foregroundStyle(.white)
                .frame(width: 17, height: 16)
                .background(LinearGradient(colors: [Color.indigo, Color(red: 0.34, green: 0.25, blue: 0.82)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 0.75))
                .offset(x: 1.5, y: 1.5)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private var floatingStack: some View {
        ZStack {
            ForEach([2, 1, 0], id: \.self) { index in
                if let image = NSImage(named: Self.artworkNames[index]) {
                    VStack(spacing: 0) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        if index == 0 {
                            countLabel.frame(height: 18)
                        }
                    }
                    .padding(4)
                    .frame(width: 62, height: 80, alignment: .top)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                    }
                    .rotationEffect(.degrees([0, -10, 10][index]))
                    .offset(x: [0, -7, 7][index], y: [5, -3, -3][index])
                }
            }
        }
    }
}

struct MagneticFanPagerView: View {
    let first: Int
    let last: Int
    let total: Int
    let page: Int
    let pageCount: Int
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.up").frame(width: 24, height: 24)
            }.clickCursor()
            .buttonStyle(.plain)
            .help(L10n.text("magnetic.previousGroup"))
            .accessibilityLabel(L10n.text("magnetic.previousGroup"))
            .disabled(page == 0)
            Text(L10n.text("magnetic.pageRange", first, last, total))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            Button(action: onNext) {
                Image(systemName: "chevron.down").frame(width: 24, height: 24)
            }.clickCursor()
            .buttonStyle(.plain)
            .help(L10n.text("magnetic.nextGroup"))
            .accessibilityLabel(L10n.text("magnetic.nextGroup"))
            .disabled(page + 1 >= pageCount)
        }
        .padding(.horizontal, 5)
        .frame(height: 32)
        .foregroundStyle(OrbitalPalette.blue)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
    }
}

struct MagneticBoxContents: View {
    let items: [HistoryItem]
    let historyStore: HistoryStore
    let onExtract: (HistoryItem) -> Void
    let onCopy: (HistoryItem) -> Void
    let onEdit: (HistoryItem) -> Void
    let onRetrieve: (HistoryItem) -> Void
    let onHover: (HistoryItem, Bool) -> Void
    let onClose: () -> Void
    var page: Int = 0
    var onPageChange: (Int) -> Void = { _ in }

    private var pageCount: Int { max(1, (items.count + 19) / 20) }
    private var safePage: Int { min(max(page, 0), pageCount - 1) }
    private var pageItems: [HistoryItem] { Array(items.dropFirst(safePage * 20).prefix(20)) }

    var body: some View {
        GeometryReader { geometry in
            let availableWidth = max(110, geometry.size.width - 32)
            let columnCount = max(1, Int((availableWidth + 12) / 122))
            let rowCount = max(1, (pageItems.count + columnCount - 1) / columnCount)
            let footerHeight: CGFloat = pageCount > 1 ? 40 : 0
            let availableHeight = geometry.size.height - 32 - 50 - footerHeight
            let thumbnailHeight = max(56, min(104, floor(
                (availableHeight - CGFloat(rowCount - 1) * 12) / CGFloat(rowCount) - 30)))

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 16)).foregroundStyle(OrbitalPalette.blue)
                        .frame(width: 34, height: 34)
                        .background(OrbitalPalette.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("magnetic.collectionTitle", items.count)).font(.headline)
                        if !items.isEmpty {
                            Text(L10n.text("magnetic.galleryHint")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
                    }.clickCursor()
                    .buttonStyle(.plain)
                    .help(L10n.text("common.close"))
                    .accessibilityLabel(L10n.text("common.close"))
                    .keyboardShortcut(.cancelAction)
                }
                if items.isEmpty {
                    ContentUnavailableView(L10n.text("magnetic.emptyBox"), systemImage: "archivebox")
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 110), spacing: 12),
                                                 count: columnCount), spacing: 12) {
                            ForEach(pageItems) { item in
                                MagneticBoxThumbnail(
                                    item: item, historyStore: historyStore, thumbnailHeight: thumbnailHeight,
                                    onExtract: { onExtract(item) }, onCopy: { onCopy(item) },
                                    onEdit: { onEdit(item) }, onRetrieve: { onRetrieve(item) },
                                    onHover: { onHover(item, $0) })
                            }
                        }
                    }
                    .id(safePage)
                    if pageCount > 1 { pagination }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .background(TrayPanelBackdrop())
        }
    }

    private var pagination: some View {
        HStack(spacing: 10) {
            Button { onPageChange(max(0, safePage - 1)) } label: {
                Image(systemName: "chevron.left").frame(width: 24, height: 24)
            }.clickCursor()
            .buttonStyle(.plain)
            .help(L10n.text("magnetic.previousPage"))
            .accessibilityLabel(L10n.text("magnetic.previousPage"))
            .disabled(safePage == 0)
            Text(L10n.text("magnetic.pageRange", safePage * 20 + 1,
                           min(items.count, (safePage + 1) * 20), items.count))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .frame(maxWidth: .infinity)
            Button { onPageChange(min(pageCount - 1, safePage + 1)) } label: {
                Image(systemName: "chevron.right").frame(width: 24, height: 24)
            }.clickCursor()
            .buttonStyle(.plain)
            .help(L10n.text("magnetic.nextPage"))
            .accessibilityLabel(L10n.text("magnetic.nextPage"))
            .disabled(safePage + 1 >= pageCount)
            Picker("", selection: Binding(get: { safePage }, set: { onPageChange($0) })) {
                ForEach(0..<pageCount, id: \.self) { pageIndex in
                    Text(L10n.text("magnetic.collectionPage", pageIndex + 1, pageCount))
                        .tag(pageIndex)
                }
            }.clickCursor()
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 80)
            .help(L10n.text("magnetic.collectionPage", safePage + 1, pageCount))
            .accessibilityLabel(L10n.text("magnetic.collectionPage", safePage + 1, pageCount))
        }
        .frame(height: 28)
    }
}

final class MagneticBoxContentsHostingView: MagneticPassiveHostingView<MagneticBoxContents> {
    private var routingScroll = false

    private func embeddedScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.embeddedScrollView(in: $0) }.first
    }

    override func scrollWheel(with event: NSEvent) {
        // AppKit can forward a wheel at the end of the document back to this responder.
        // Consume it here, including wheels over padding, rather than passing it to another window.
        guard !routingScroll else { return }
        guard let scroll = embeddedScrollView(in: self) else { return }
        routingScroll = true
        defer { routingScroll = false }
        scroll.scrollWheel(with: event)
    }
}

private struct MagneticBoxThumbnail: View {
    let item: HistoryItem
    let historyStore: HistoryStore
    let thumbnailHeight: CGFloat
    let onExtract: () -> Void
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onRetrieve: () -> Void
    let onHover: (Bool) -> Void
    @State private var image: NSImage?
    @State private var isLoading = true
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            if let image {
                Button(action: onExtract) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(OrbitalPalette.nodeFill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(alignment: .topTrailing) {
                            if isHovered {
                                Image(systemName: "pin.fill").font(.caption).foregroundStyle(.white)
                                    .frame(width: 21, height: 21).background(OrbitalPalette.blue, in: Circle())
                                    .padding(4).allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).clickCursor()
                .frame(height: thumbnailHeight)
                .accessibilityLabel(L10n.text("overlay.pin") + " " + L10n.text("history.dimension", item.pixelWidth, item.pixelHeight))
                .help(L10n.text("overlay.pin"))
                .contextMenu {
                    Button(L10n.text("overlay.pin"), action: onExtract)
                    Button(L10n.text("common.copy"), action: onCopy)
                    Button(L10n.text("magnetic.edit"), action: onEdit)
                    Divider()
                    Button(L10n.text("magnetic.locate"), action: onRetrieve)
                }
                HStack(spacing: 2) {
                    Text(item.createdAt, format: .dateTime.month(.defaultDigits).day().hour().minute())
                        .font(.system(size: 10)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(action: onRetrieve) {
                        Image(systemName: "scope").frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).clickCursor()
                    .foregroundStyle(isHovered ? OrbitalPalette.blue : Color.secondary)
                    .accessibilityLabel(L10n.text("magnetic.locate"))
                    .help(L10n.text("magnetic.locate"))
                }
                .padding(.leading, 3).frame(height: 24)
            } else {
                Group {
                    if isLoading { ProgressView().controlSize(.small) }
                    else { Image(systemName: "photo.badge.exclamationmark").help(L10n.text("history.imageMissing")) }
                }
                .frame(maxWidth: .infinity).frame(height: thumbnailHeight + 24)
            }
        }
        .padding(3)
        .background(isHovered ? OrbitalPalette.blue.opacity(0.09) : OrbitalPalette.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isHovered ? OrbitalPalette.blue : Color.primary.opacity(0.10), lineWidth: isHovered ? 1.5 : 0.5)
                .allowsHitTesting(false)
        }
        .onHover { entered in
            isHovered = entered
            if image != nil { onHover(entered) }
        }
        .onDisappear { isHovered = false; onHover(false) }
        .task(id: item.id) {
            let result = await historyStore.thumbnail(for: item, maxPixelSize: 260)
            guard !Task.isCancelled else { return }
            image = result
            isLoading = false
            if isHovered && result != nil { onHover(true) }
        }
    }
}
