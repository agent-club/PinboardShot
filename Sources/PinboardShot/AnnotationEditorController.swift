import AppKit

struct AnnotationEditResult: @unchecked Sendable {
    let image: NSImage
    let disposition: SelectionDisposition
    var draft: AnnotationDraft? = nil
}

@MainActor
final class AnnotationEditorController: NSObject, NSWindowDelegate {
    private var continuation: CheckedContinuation<AnnotationEditResult?, Never>?
    private var windowController: NSWindowController?
    private var canvas: AnnotationCanvasView?
    private weak var undoButton: NSButton?
    private weak var redoButton: NSButton?
    private weak var widthSlider: NSSlider?
    private var selectedTool: AnnotationTool = .mosaic
    private var draftCheckbox: NSButton?
    private weak var toolControl: NSSegmentedControl?
    private var redactionControls: [NSButton] = []
    private var redactionTask: Task<Void, Never>? {
        didSet { redactionControls.forEach { $0.isEnabled = redactionTask == nil } }
    }

    func edit(image: NSImage, draft: AnnotationDraft? = nil, initialTool: AnnotationTool = .mosaic,
              keepDraft: Bool? = nil) async -> AnnotationEditResult? {
        guard continuation == nil,
              let source = draft == nil ? image.cgImageValue : try? draft?.sourceImage() else { return nil }
        let window = makeWindow(source: source, logicalSize: draft?.logicalSize ?? image.size, strokes: draft?.strokes ?? [])
        draftCheckbox?.state = (keepDraft ?? (draft != nil || EditableDraftSettings.isEnabled())) ? .on : .off
        if let index = AnnotationTool.editorTools.firstIndex(of: initialTool), let toolControl {
            toolControl.selectedSegment = index
            toolChanged(toolControl)
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            NSApp.activate(ignoringOtherApps: true)
            windowController = NSWindowController(window: window)
            windowController?.showWindow(nil)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(canvas)
        }
    }

    private func makeWindow(source: CGImage, logicalSize: CGSize, strokes: [AnnotationStroke]) -> NSWindow {
        selectedTool = .mosaic
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 920, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("annotation.title")
        window.minSize = CGSize(width: 840, height: 480)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let root = NSView(frame: window.contentLayoutRect)
        root.autoresizingMask = [.width, .height]
        let canvas = AnnotationCanvasView(sourceImage: source, logicalSize: logicalSize, initialStrokes: strokes)
        canvas.allowsViewportNavigation = true
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.onHistoryChanged = { [weak self] canUndo, canRedo in
            self?.undoButton?.isEnabled = canUndo
            self?.redoButton?.isEnabled = canRedo
        }
        self.canvas = canvas

        let tools = ActionSegmentedControl(labels: AnnotationTool.editorTools.map { L10n.text($0.titleKey) }, trackingMode: .selectOne, target: self, action: #selector(toolChanged(_:)))
        tools.selectedSegment = 0
        tools.controlSize = .small
        toolControl = tools
        for (index, tool) in AnnotationTool.editorTools.enumerated() {
            tools.setImage(tool.customToolbarImage ?? NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: L10n.text(tool.titleKey)), forSegment: index)
            tools.setLabel("", forSegment: index)
            tools.setToolTip(L10n.text(tool.titleKey), forSegment: index)
            tools.setWidth(38, forSegment: index)
        }

        let colorWell = AnchoredColorWell()
        colorWell.color = .systemRed
        colorWell.target = self
        colorWell.action = #selector(colorChanged(_:))
        colorWell.toolTip = L10n.text("annotation.color")

        let widthSlider = NSSlider(
            value: Double(AnnotationStyleSettings.brushPixelWidth(for: selectedTool)),
            minValue: Double(AnnotationStyleSettings.minimumBrushPixelWidth),
            maxValue: Double(AnnotationStyleSettings.maximumBrushPixelWidth),
            target: self,
            action: #selector(widthChanged(_:))
        )
        widthSlider.frame.size.width = 110
        widthSlider.toolTip = L10n.text("annotation.width")
        self.widthSlider = widthSlider
        canvas.onSelectedAnnotationStyleChanged = { [weak self, weak tools, weak colorWell, weak widthSlider] tool, color, width in
            self?.selectedTool = tool
            tools?.selectedSegment = AnnotationTool.editorTools.firstIndex(of: tool) ?? 0
            colorWell?.color = color
            widthSlider?.doubleValue = Double(width)
        }
        canvas.onSelectedTextStyleChanged = { [weak colorWell, weak widthSlider] color, width in
            colorWell?.color = color
            widthSlider?.doubleValue = Double(width)
        }

        let undo = button(titleKey: "annotation.undo", symbol: "arrow.uturn.backward", action: #selector(undo))
        let redo = button(titleKey: "annotation.redo", symbol: "arrow.uturn.forward", action: #selector(redo))
        let clear = button(titleKey: "annotation.clear", symbol: "trash", action: #selector(clear))
        let crop = button(titleKey: "annotation.crop", symbol: "crop", action: #selector(cropToRectangle))
        let rotate = button(titleKey: "annotation.rotate", symbol: "rotate.right", action: #selector(rotateClockwise))
        let smartRedact = button(titleKey: "annotation.smartRedact", symbol: "eye.slash", action: #selector(smartRedact))
        undo.isEnabled = false
        redo.isEnabled = false
        undoButton = undo
        redoButton = redo

        let topBar = NSStackView(views: [tools, separator(), colorWell, widthSlider, separator(), undo, redo, clear, crop, rotate, smartRedact])
        topBar.orientation = .horizontal
        topBar.alignment = .centerY
        topBar.spacing = 10
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let toolbarScroll = NSScrollView()
        toolbarScroll.translatesAutoresizingMaskIntoConstraints = false
        toolbarScroll.hasHorizontalScroller = true
        toolbarScroll.drawsBackground = false
        toolbarScroll.documentView = topBar

        let draftCheckbox = ActionButton(checkboxWithTitle: L10n.text("feature.draft.keep"), target: nil, action: nil)
        draftCheckbox.toolTip = L10n.text("feature.draft.privacy")
        self.draftCheckbox = draftCheckbox
        let rulerUnit = ActionPopUpButton()
        rulerUnit.addItems(withTitles: RulerUnit.allCases.map(\.title))
        rulerUnit.target = self
        rulerUnit.action = #selector(rulerUnitChanged(_:))
        rulerUnit.toolTip = L10n.text("feature.ruler.units")
        let rulerMode = ActionPopUpButton()
        rulerMode.addItems(withTitles: RulerMode.allCases.map(\.title))
        rulerMode.target = self
        rulerMode.action = #selector(rulerModeChanged(_:))
        rulerMode.toolTip = L10n.text("feature.ruler.modes")

        let cancel = ActionButton(title: L10n.text("common.cancel"), target: self, action: #selector(cancel))
        let copy = ActionButton(title: L10n.text("annotation.copy"), target: self, action: #selector(copyResult))
        let pin = ActionButton(title: L10n.text("annotation.pin"), target: self, action: #selector(pinResult))
        redactionControls = [smartRedact, crop, rotate, copy, pin]
        copy.keyEquivalent = "\r"
        pin.bezelStyle = .rounded
        let rulerBar = NSStackView(views: [NSTextField(labelWithString: L10n.text("annotation.tool.ruler")), rulerUnit, rulerMode])
        rulerBar.orientation = .horizontal
        rulerBar.spacing = 10
        rulerBar.translatesAutoresizingMaskIntoConstraints = false
        let zoomOut = button(titleKey: "annotation.zoom.out", symbol: "minus.magnifyingglass", action: #selector(zoomOut))
        let zoomIn = button(titleKey: "annotation.zoom.in", symbol: "plus.magnifyingglass", action: #selector(zoomIn))
        let zoomLabel = NSTextField(labelWithString: "100%")
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        zoomLabel.alignment = .center
        zoomLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let zoomFit = ActionButton(title: L10n.text("annotation.zoom.fit"), target: self, action: #selector(zoomToFit))
        zoomFit.toolTip = L10n.text("annotation.zoom.fitHelp")
        let zoomActual = ActionButton(title: "100%", target: self, action: #selector(zoomToActualSize))
        zoomActual.toolTip = L10n.text("annotation.zoom.actualHelp")
        let zoomBar = NSStackView(views: [zoomOut, zoomLabel, zoomIn, zoomFit, zoomActual])
        zoomBar.orientation = .horizontal
        zoomBar.alignment = .centerY
        zoomBar.spacing = 8
        zoomBar.translatesAutoresizingMaskIntoConstraints = false
        zoomBar.toolTip = L10n.text("annotation.zoom.navigationHelp")
        canvas.onZoomChanged = { [weak canvas, weak zoomLabel, weak zoomOut, weak zoomIn] scale in
            guard let canvas else { return }
            zoomLabel?.stringValue = String(format: scale < 0.1 ? "%.1f%%" : "%.0f%%", scale * 100)
            zoomOut?.isEnabled = scale > canvas.minimumZoomScale
            zoomIn?.isEnabled = scale < canvas.maximumZoomScale
        }
        let bottomBar = NSStackView(views: [draftCheckbox, NSView(), cancel, copy, pin])
        bottomBar.orientation = .horizontal
        bottomBar.alignment = .centerY
        bottomBar.spacing = 10
        bottomBar.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(toolbarScroll)
        root.addSubview(canvas)
        root.addSubview(bottomBar)
        root.addSubview(rulerBar)
        root.addSubview(zoomBar)
        NSLayoutConstraint.activate([
            toolbarScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            toolbarScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            toolbarScroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            toolbarScroll.heightAnchor.constraint(equalToConstant: 50),
            topBar.leadingAnchor.constraint(equalTo: toolbarScroll.contentView.leadingAnchor),
            topBar.topAnchor.constraint(equalTo: toolbarScroll.contentView.topAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 34),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            canvas.topAnchor.constraint(equalTo: toolbarScroll.bottomAnchor, constant: 10),
            canvas.bottomAnchor.constraint(equalTo: rulerBar.topAnchor, constant: -12),
            rulerBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            rulerBar.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -10),
            rulerBar.heightAnchor.constraint(equalToConstant: 26),
            zoomBar.leadingAnchor.constraint(greaterThanOrEqualTo: rulerBar.trailingAnchor, constant: 12),
            zoomBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            zoomBar.centerYAnchor.constraint(equalTo: rulerBar.centerYAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            bottomBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            bottomBar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            bottomBar.heightAnchor.constraint(equalToConstant: 34)
        ])
        window.contentView = root
        window.center()
        widthChanged(widthSlider)
        return window
    }

    private func button(titleKey: String, symbol: String, action: Selector) -> NSButton {
        let button = ActionButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: L10n.text(titleKey))!, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = L10n.text(titleKey)
        return button
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.frame.size = CGSize(width: 1, height: 24)
        return box
    }

    @objc private func toolChanged(_ sender: NSSegmentedControl) {
        guard AnnotationTool.editorTools.indices.contains(sender.selectedSegment) else { return }
        selectedTool = AnnotationTool.editorTools[sender.selectedSegment]
        let width = AnnotationStyleSettings.brushPixelWidth(for: selectedTool)
        widthSlider?.doubleValue = Double(width)
        canvas?.tool = selectedTool
        canvas?.brushPixelWidth = width
    }

    @objc private func colorChanged(_ sender: NSColorWell) { canvas?.annotationColor = sender.color }
    @objc private func widthChanged(_ sender: NSSlider) {
        let width = CGFloat(sender.doubleValue)
        AnnotationStyleSettings.setBrushPixelWidth(width, for: selectedTool)
        canvas?.brushPixelWidth = AnnotationStyleSettings.clampedBrushPixelWidth(width)
    }
    @objc private func undo() { canvas?.undo() }
    @objc private func redo() { canvas?.redo() }
    @objc private func clear() { canvas?.clear() }
    @objc private func cropToRectangle() {
        guard canvas?.cropToSelectedRectangle() == true else { NSSound.beep(); return }
    }
    @objc private func rotateClockwise() { canvas?.rotateClockwise() }
    @objc private func zoomIn() { canvas?.setZoomScale((canvas?.zoomScale ?? 1) * 1.25) }
    @objc private func zoomOut() { canvas?.setZoomScale((canvas?.zoomScale ?? 1) / 1.25) }
    @objc private func zoomToFit() { canvas?.zoomToFit() }
    @objc private func zoomToActualSize() { canvas?.setZoomScale(1) }
    @objc private func rulerUnitChanged(_ sender: NSPopUpButton) {
        canvas?.rulerUnit = RulerUnit.allCases[sender.indexOfSelectedItem]
    }
    @objc private func rulerModeChanged(_ sender: NSPopUpButton) {
        canvas?.rulerMode = RulerMode.allCases[sender.indexOfSelectedItem]
        if let index = AnnotationTool.editorTools.firstIndex(of: .ruler), let toolControl {
            toolControl.selectedSegment = index
            toolChanged(toolControl)
        }
    }
    @objc private func smartRedact() {
        guard redactionTask == nil, let canvas else { return }
        let source = canvas.sourceImageForAnalysis
        redactionTask = Task { @MainActor [weak self, weak canvas] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try TextRecognitionService.sensitiveRegions(in: source) }
            }.value
            // A closed editor can be reused for another image before Vision finishes.
            guard !Task.isCancelled, let self, let canvas, self.canvas === canvas else { return }
            defer { self.redactionTask = nil }
            guard canvas.sourceImageForAnalysis === source else { return }
            switch result {
            case .failure(let error):
                NSAlert(error: error).runModal()
            case .success(let regions) where regions.isEmpty:
                let alert = NSAlert()
                alert.messageText = L10n.text("annotation.smartRedactNone")
                alert.runModal()
            case .success(let regions):
                canvas.addRedactionRegions(regions)
            }
        }
    }
    @objc private func cancel() { finish(nil) }
    @objc private func copyResult() { finishResult(disposition: .copy) }
    @objc private func pinResult() { finishResult(disposition: .pin) }

    private func finishResult(disposition: SelectionDisposition) {
        guard redactionTask == nil, let canvas else { return }
        do {
            guard let image = canvas.renderedImage() else { throw PinboardShotError.imageEncodingFailed }
            let draft = draftCheckbox?.state == .on ? try canvas.editableDraft() : nil
            finish(AnnotationEditResult(image: image, disposition: disposition, draft: draft))
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    private func finish(_ result: AnnotationEditResult?, closeWindow: Bool = true) {
        guard let continuation else { return }
        self.continuation = nil
        redactionTask?.cancel()
        redactionTask = nil
        redactionControls.removeAll()
        windowController?.window?.delegate = nil
        if closeWindow { windowController?.close() }
        windowController = nil
        canvas = nil
        continuation.resume(returning: result)
    }

    func windowWillClose(_ notification: Notification) { finish(nil, closeWindow: false) }
    func windowDidResignKey(_ notification: Notification) { canvas?.cancelViewportNavigation() }
}

final class AnnotationTextField: NSTextField {
    static let backgroundAlpha: CGFloat = 0.74
    static let cornerRadius: CGFloat = 7
    var onEmptyDoubleClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureAppearance()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureAppearance()
    }

    private func configureAppearance() {
        // 关闭 AppKit 原生亮色 bezel，由截图工具自己的暗色表面承载输入状态。
        isBezeled = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(Self.backgroundAlpha).cgColor
        layer?.cornerRadius = Self.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        layer?.masksToBounds = true
        cell?.usesSingleLineMode = true
        cell?.lineBreakMode = .byTruncatingTail
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2, stringValue.isEmpty {
            onEmptyDoubleClick?()
            return
        }
        super.mouseDown(with: event)
    }
}

private struct OCRSourceImage: @unchecked Sendable {
    let image: CGImage
}

final class AnnotationCanvasView: NSView, NSTextFieldDelegate {
    var tool: AnnotationTool = .mosaic {
        didSet {
            guard tool != oldValue else { return }
            cancelDrawingGesture()
            if oldValue == .text { commitPendingText() }
            finishRectangleDrag(commit: false)
            selectedRectangleIndex = nil
            if tool != .text {
                finishTextDrag(commit: false)
                selectText(at: nil)
            }
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }
    var annotationColor: NSColor = .systemRed {
        didSet {
            applyCurrentStyleToSelectedText()
            applyCurrentStyleToSelectedAnnotation()
        }
    }
    var brushPixelWidth: CGFloat = AnnotationStyleSettings.defaultBrushPixelWidth(for: .mosaic) {
        didSet {
            applyCurrentStyleToSelectedText()
            applyCurrentStyleToSelectedAnnotation()
        }
    }
    var arrowDrawingMode: AnnotationArrowMode = .straight
    var rulerUnit: RulerUnit = .pixels {
        didSet {
            guard rulerUnit != oldValue, let selectedRectangleIndex,
                  history.strokes.indices.contains(selectedRectangleIndex) else { return }
            var stroke = history.strokes[selectedRectangleIndex]
            guard stroke.tool == .ruler, stroke.text?.isEmpty == false,
                  let first = stroke.points.first, let last = stroke.points.last else { return }
            stroke.text = RulerMeasurement.label(from: first, to: last,
                size: rulerUnit == .pixels ? CGSize(width: sourceImage.width, height: sourceImage.height) : logicalSize,
                unit: rulerUnit)
            history.replace(at: selectedRectangleIndex, with: stroke)
            rebuildCache()
        }
    }
    var rulerMode: RulerMode = .distance
    var onHistoryChanged: ((Bool, Bool) -> Void)?
    var onDoubleClick: (() -> Void)?
    var onSelectedTextStyleChanged: ((NSColor, CGFloat) -> Void)?
    var onSelectedAnnotationStyleChanged: ((AnnotationTool, NSColor, CGFloat) -> Void)?
    var onSelectedArrowModeChanged: ((AnnotationArrowMode) -> Void)?
    var strokes: [AnnotationStroke] { history.strokes }
    var currentRenderedImage: NSImage { cachedImage }
    var sourceImageForAnalysis: CGImage { sourceImage }
    // 选区浮层复用此视图；仅独立标注编辑器启用缩放和平移，避免拦截选区手势。
    var allowsViewportNavigation = false
    var onZoomChanged: ((CGFloat) -> Void)?
    var zoomScale: CGFloat { requestedZoomScale ?? fitZoomScale }
    var minimumZoomScale: CGFloat { min(0.1, fitZoomScale) }
    var maximumZoomScale: CGFloat { max(8, fitZoomScale) }
    private var requestedZoomScale: CGFloat?
    private var panOffset = CGPoint.zero
    private var panStartPoint: CGPoint?
    private var panStartOffset = CGPoint.zero
    private var isSpacePressed = false
    private var previousViewportSize: CGSize?

    private var sourceImage: CGImage
    private var logicalSize: CGSize
    private let contentInset: CGFloat
    private var history = AnnotationHistory()
    // 按下只记录起点；跨过视图坐标中的拖动阈值才预览、提交，避免点击和手抖留下点。
    private static let drawingDragThreshold: CGFloat = 3
    private var pendingStroke: AnnotationStroke?
    private var currentStroke: AnnotationStroke?
    private var cachedImage: NSImage
    // 拖动预览和落笔共用同一张像素化底图，换图时释放。
    private var mosaicPreview: (pixelation: AnnotationRenderer.Pixelation, image: NSImage)?
    private var doubleClickTracker = SelectionDoubleClickTracker()
    // 输入框只承载临时编辑；索引区分新增与替换，选中索引负责画布反馈和工具栏样式回填。
    private weak var activeTextField: NSTextField?
    private var activeTextAnchor: CGPoint?
    private var activeTextIndex: Int?
    private var selectedTextIndex: Int?
    // 拖动期间只移动轻量预览，松手后才替换历史中的文字，避免每一帧都产生撤销记录。
    private var textDragIndex: Int?
    private var textDragStartPoint: CGPoint?
    private var textDragOriginalStroke: AnnotationStroke?
    private var textDragPreviewStroke: AnnotationStroke?
    private var textDragDidMove = false
    // 非文字标注沿用“预览后一次提交”语义，避免拖动每一帧都进入撤销栈。
    private var selectedRectangleIndex: Int?
    private var rectangleDragIndex: Int?
    private var rectangleDragStartPoint: CGPoint?
    private var rectangleDragOriginalStroke: AnnotationStroke?
    private var rectangleDragPreviewStroke: AnnotationStroke?
    private var rectangleDragDidMove = false
    // 从已选文字回填颜色和字号时禁止反向写历史，避免一次选中被误记为一次编辑。
    private var isSynchronizingTextStyle = false

    init(sourceImage: CGImage, logicalSize: CGSize, contentInset: CGFloat = 10, initialStrokes: [AnnotationStroke] = []) {
        self.sourceImage = sourceImage
        self.logicalSize = logicalSize
        self.contentInset = contentInset
        history = AnnotationHistory(strokes: initialStrokes)
        cachedImage = NSImage(cgImage: sourceImage, size: logicalSize)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        if !initialStrokes.isEmpty { rebuildCache() }
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        guard allowsViewportNavigation else { return }
        if previousViewportSize != bounds.size {
            // 窗口改变尺寸前结束临时编辑，避免输入框继续使用旧的显示坐标。
            prepareForViewportChange()
            previousViewportSize = bounds.size
        }
        panOffset = clampedPanOffset(panOffset)
        onZoomChanged?(zoomScale)
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func setZoomScale(_ scale: CGFloat, anchoredAt point: CGPoint? = nil) {
        guard allowsViewportNavigation, scale.isFinite, scale > 0 else { return }
        prepareForViewportChange()
        let anchor = point ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let oldRect = imageRect
        let oldScale = zoomScale
        requestedZoomScale = min(max(scale, minimumZoomScale), maximumZoomScale)
        // 保持指针下的原图坐标不变；缩放只改变显示变换，不写入笔迹或导出尺寸。
        let ratio = zoomScale / max(oldScale, 0.0001)
        panOffset = clampedPanOffset(CGPoint(
            x: anchor.x + (oldRect.midX - anchor.x) * ratio - bounds.midX,
            y: anchor.y + (oldRect.midY - anchor.y) * ratio - bounds.midY
        ))
        viewportDidChange()
    }

    func zoomToFit() {
        guard allowsViewportNavigation else { return }
        prepareForViewportChange()
        requestedZoomScale = nil
        panOffset = .zero
        viewportDidChange()
    }

    private func prepareForViewportChange() {
        cancelDrawingGesture()
        finishTextDrag(commit: false)
        finishRectangleDrag(commit: false)
        commitPendingText()
        panStartPoint = nil
        window?.makeFirstResponder(self)
    }

    private func viewportDidChange() {
        doubleClickTracker.reset()
        onZoomChanged?(zoomScale)
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    private func clampedPanOffset(_ offset: CGPoint) -> CGPoint {
        let viewport = bounds.insetBy(dx: contentInset, dy: contentInset)
        let maxX = max(0, (logicalSize.width * zoomScale - viewport.width) / 2)
        let maxY = max(0, (logicalSize.height * zoomScale - viewport.height) / 2)
        return CGPoint(x: min(max(offset.x, -maxX), maxX), y: min(max(offset.y, -maxY), maxY))
    }

    override func magnify(with event: NSEvent) {
        guard allowsViewportNavigation else { super.magnify(with: event); return }
        setZoomScale(zoomScale * max(0.1, 1 + event.magnification),
                     anchoredAt: convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        guard allowsViewportNavigation else { super.scrollWheel(with: event); return }
        if event.modifierFlags.contains(.command) {
            setZoomScale(zoomScale * exp(event.scrollingDeltaY * 0.01),
                         anchoredAt: convert(event.locationInWindow, from: nil))
        } else {
            prepareForViewportChange()
            let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
            panOffset = clampedPanOffset(CGPoint(
                x: panOffset.x + event.scrollingDeltaX * multiplier,
                y: panOffset.y + event.scrollingDeltaY * multiplier
            ))
            viewportDidChange()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard allowsViewportNavigation, event.modifierFlags.contains(.command), activeTextField == nil else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "+", "=": setZoomScale(zoomScale * 1.25)
        case "-": setZoomScale(zoomScale / 1.25)
        case "0": zoomToFit()
        case "1": setZoomScale(1)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        if allowsViewportNavigation, event.keyCode == 49 {
            isSpacePressed = true
            window?.invalidateCursorRects(for: self)
        } else {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if allowsViewportNavigation, event.keyCode == 49 {
            isSpacePressed = false
            window?.invalidateCursorRects(for: self)
        } else {
            super.keyUp(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        cancelViewportNavigation()
        return super.resignFirstResponder()
    }

    func cancelViewportNavigation() {
        // 切走窗口时可能收不到空格的 keyUp，不能把平移状态带到下一次标注。
        isSpacePressed = false
        panStartPoint = nil
        window?.invalidateCursorRects(for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let rect = imageRect
        cachedImage.draw(in: rect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        if let currentStroke, hasDrawableGeometry(currentStroke) { drawPreview(currentStroke, in: rect) }
        if let textDragPreviewStroke {
            drawTextPreview(textDragPreviewStroke, in: rect)
            drawTextSelection(for: textDragPreviewStroke, in: rect)
        } else if activeTextField == nil,
           let selectedTextIndex,
           history.strokes.indices.contains(selectedTextIndex) {
            drawTextSelection(for: history.strokes[selectedTextIndex], in: rect)
        }
        if let rectangleDragPreviewStroke {
            drawPreview(rectangleDragPreviewStroke, in: rect)
            drawAnnotationSelection(for: rectangleDragPreviewStroke, in: rect)
        } else if let selectedRectangleIndex,
                  history.strokes.indices.contains(selectedRectangleIndex) {
            drawAnnotationSelection(for: history.strokes[selectedRectangleIndex], in: rect)
        }
        // Both drawing and moving a mosaic sample the original bitmap.
        if currentStroke?.tool == .mosaic || rectangleDragPreviewStroke?.tool == .mosaic {
            for mask in history.strokes where mask.tool == .redaction {
                drawPreview(mask, in: rect)
            }
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if allowsViewportNavigation, isSpacePressed {
            addCursorRect(bounds, cursor: panStartPoint == nil ? .openHand : .closedHand)
            return
        }
        if tool == .text, activeTextField == nil {
            for stroke in history.strokes where stroke.tool == .text {
                addCursorRect(textBounds(for: stroke, in: imageRect).insetBy(dx: -6, dy: -6), cursor: .openHand)
            }
        } else {
            for stroke in history.strokes where stroke.tool == tool && supportsDirectEditing(stroke.tool) {
                addCursorRect(annotationBounds(for: stroke, in: imageRect).insetBy(dx: -6, dy: -6), cursor: .openHand)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        pendingStroke = nil
        currentStroke = nil
        let point = convert(event.locationInWindow, from: nil)
        if allowsViewportNavigation, isSpacePressed {
            prepareForViewportChange()
            panStartPoint = point
            panStartOffset = panOffset
            NSCursor.closedHand.set()
            return
        }
        guard imageRect.contains(point) else { return }
        if allowsViewportNavigation, tool != .text { window?.makeFirstResponder(self) }
        if tool == .text {
            commitPendingText()
            if let index = textStrokeIndex(at: point) {
                selectText(at: index)
                if event.clickCount >= 2 {
                    beginTextEntry(at: point, editing: index)
                } else {
                    beginTextDrag(at: point, index: index)
                }
            } else if let index = editableStrokeIndex(at: point) {
                activateEditableStroke(at: point, index: index)
            } else if event.clickCount >= 2 {
                selectText(at: nil)
                onDoubleClick?()
            } else {
                selectText(at: nil)
                beginTextEntry(at: point, editing: nil)
            }
            return
        }
        if event.clickCount >= 2 ||
            doubleClickTracker.registerClick(timestamp: event.timestamp, point: point) {
            // 单击没有写入历史，双击完成无需撤销补偿，也不会在重做中恢复误点。
            cancelDrawingGesture()
            onDoubleClick?()
            return
        }
        if let index = textStrokeIndex(at: point) {
            tool = .text
            selectText(at: index)
            beginTextDrag(at: point, index: index)
            return
        }
        if let index = editableStrokeIndex(at: point) {
            activateEditableStroke(at: point, index: index)
            return
        }
        selectedRectangleIndex = nil
        let normalized = normalizedPoint(point)
        pendingStroke = AnnotationStroke(
            tool: tool,
            points: [normalized],
            color: AnnotationColor(annotationColor),
            width: brushPixelWidth / CGFloat(max(1, min(sourceImage.width, sourceImage.height)))
        )
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if panStartPoint != nil {
            updatePan(to: convert(event.locationInWindow, from: nil))
            return
        }
        if textDragIndex != nil {
            updateTextDrag(to: convert(event.locationInWindow, from: nil))
            return
        }
        if rectangleDragIndex != nil {
            doubleClickTracker.reset()
            updateRectangleDrag(to: convert(event.locationInWindow, from: nil))
            return
        }
        updateDrawingStroke(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        if panStartPoint != nil {
            updatePan(to: convert(event.locationInWindow, from: nil))
            panStartPoint = nil
            window?.invalidateCursorRects(for: self)
            return
        }
        if textDragIndex != nil {
            finishTextDrag(commit: true)
            return
        }
        if rectangleDragIndex != nil {
            finishRectangleDrag(commit: true)
            return
        }
        // 松手也参与判定，保留快速拖动的终点，即使系统未发送中间拖动事件。
        updateDrawingStroke(at: convert(event.locationInWindow, from: nil))
        let completedStroke = currentStroke ?? (pendingStroke?.tool == .number ? pendingStroke : nil)
        pendingStroke = nil
        currentStroke = nil
        needsDisplay = true
        guard var stroke = completedStroke, hasDrawableGeometry(stroke) else { return }
        if stroke.tool == .arrow, arrowDrawingMode == .freehand {
            let rect = imageRect
            let displayPoints = stroke.points.map {
                CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
            }
            stroke.points = AnnotationGeometry.smoothedGesturePoints(
                displayPoints,
                minimumDistance: max(0.75, brushPixelWidth * 0.12)
            ).map {
                CGPoint(
                    x: min(max(($0.x - rect.minX) / rect.width, 0), 1),
                    y: min(max(($0.y - rect.minY) / rect.height, 0), 1)
                )
            }
        }
        if stroke.tool == .ocr {
            commitOCRSelection(stroke)
            return
        }
        if stroke.tool == .number {
            if stroke.points.count == 1, let anchor = stroke.points.first { stroke.points.append(anchor) }
            let next = history.strokes.filter { $0.tool == .number }.count + 1
            stroke.text = String(next)
        }
        if stroke.tool == .ruler { updateRuler(&stroke) }
        history.append(stroke)
        if supportsDirectEditing(stroke.tool) {
            selectedRectangleIndex = history.strokes.count - 1
            notifySelectedAnnotationStyle(at: selectedRectangleIndex)
        }
        rebuildCache()
    }

    private func updateDrawingStroke(at location: CGPoint) {
        let point = normalizedPoint(location)
        if currentStroke == nil, let pendingStroke, let start = pendingStroke.points.first {
            let rect = imageRect
            let distance = hypot((point.x - start.x) * rect.width, (point.y - start.y) * rect.height)
            guard distance >= Self.drawingDragThreshold else { return }
            currentStroke = pendingStroke
            self.pendingStroke = nil
            doubleClickTracker.reset()
        }
        guard var stroke = currentStroke else { return }
        if stroke.tool == .pen || stroke.tool == .mosaic ||
            (stroke.tool == .arrow && arrowDrawingMode == .freehand) {
            if stroke.points.last != point { stroke.points.append(point) }
        } else if stroke.points.count == 1 {
            stroke.points.append(point)
        } else {
            stroke.points[1] = point
        }
        if stroke.tool == .ruler { updateRuler(&stroke) }
        currentStroke = stroke
        needsDisplay = true
    }

    private func updatePan(to point: CGPoint) {
        guard let start = panStartPoint else { return }
        panOffset = clampedPanOffset(CGPoint(
            x: panStartOffset.x + point.x - start.x,
            y: panStartOffset.y + point.y - start.y
        ))
        viewportDidChange()
    }

    private func hasDrawableGeometry(_ stroke: AnnotationStroke) -> Bool {
        guard let first = stroke.points.first, let last = stroke.points.last else { return false }
        let rect = imageRect
        let width = abs(last.x - first.x) * rect.width
        let height = abs(last.y - first.y) * rect.height
        switch stroke.tool {
        case .rectangle, .ellipse, .highlight, .ocr, .redaction:
            return min(width, height) >= Self.drawingDragThreshold
        case .line, .ruler:
            return hypot(width, height) >= Self.drawingDragThreshold
        case .arrow:
            return stroke.points.count > 2 || hypot(width, height) >= Self.drawingDragThreshold
        case .pen, .mosaic:
            // 手绘允许回到起点形成闭合路径；是否有意拖动已在待落笔阶段判定。
            return stroke.points.count > 1
        case .text, .number:
            return true
        }
    }

    private func cancelDrawingGesture() {
        pendingStroke = nil
        currentStroke = nil
        doubleClickTracker.reset()
        needsDisplay = true
    }

    func undo() {
        cancelDrawingGesture()
        finishRectangleDrag(commit: false)
        selectedRectangleIndex = nil
        finishTextDrag(commit: false)
        commitPendingText()
        selectText(at: nil)
        history.undo()
        rebuildCache()
    }

    func redo() {
        cancelDrawingGesture()
        finishRectangleDrag(commit: false)
        selectedRectangleIndex = nil
        finishTextDrag(commit: false)
        commitPendingText()
        selectText(at: nil)
        history.redo()
        rebuildCache()
    }

    func clear() {
        cancelDrawingGesture()
        finishRectangleDrag(commit: false)
        selectedRectangleIndex = nil
        finishTextDrag(commit: false)
        cancelPendingText()
        selectText(at: nil)
        history.clear()
        rebuildCache()
    }

    func commitPendingText() {
        guard let field = activeTextField, let anchor = activeTextAnchor else { return }
        let editingIndex = activeTextIndex
        activeTextField = nil
        activeTextAnchor = nil
        activeTextIndex = nil
        field.delegate = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        guard !text.isEmpty else {
            if let editingIndex {
                history.remove(at: editingIndex)
                selectText(at: nil)
                rebuildCache()
            }
            return
        }
        let stroke = AnnotationStroke(
            tool: .text,
            points: [anchor],
            color: AnnotationColor(annotationColor),
            width: normalizedTextWidth(forBrushWidth: brushPixelWidth),
            text: text
        )
        if let editingIndex, history.strokes.indices.contains(editingIndex) {
            history.replace(at: editingIndex, with: stroke)
            selectText(at: editingIndex)
        } else {
            history.append(stroke)
            selectText(at: history.strokes.count - 1)
        }
        rebuildCache()
    }

    func updateSourceImage(_ image: CGImage, logicalSize: CGSize) {
        // 选区调整后替换底图，但保留归一化笔迹，使标注随新选区同步缩放。
        cancelDrawingGesture()
        finishTextDrag(commit: false)
        sourceImage = image
        self.logicalSize = logicalSize
        mosaicPreview = nil
        rebuildCache()
    }

    func renderedImage() -> NSImage? {
        commitPendingText()
        guard let rendered = try? render(history.strokes) else { return nil }
        return NSImage(cgImage: rendered, size: logicalSize)
    }

    func editableDraft() throws -> AnnotationDraft {
        commitPendingText()
        return try AnnotationDraft(source: sourceImage, logicalSize: logicalSize, strokes: history.strokes)
    }

    private func updateRuler(_ stroke: inout AnnotationStroke) {
        guard let first = stroke.points.first, let last = stroke.points.last else { return }
        switch rulerMode {
        case .distance:
            stroke.text = RulerMeasurement.label(
                from: first, to: last,
                size: rulerUnit == .pixels ? CGSize(width: sourceImage.width, height: sourceImage.height) : logicalSize,
                unit: rulerUnit
            )
        case .horizontal:
            stroke.points = [CGPoint(x: 0, y: last.y), CGPoint(x: 1, y: last.y)]
            stroke.text = ""
        case .vertical:
            stroke.points = [CGPoint(x: last.x, y: 0), CGPoint(x: last.x, y: 1)]
            stroke.text = ""
        }
    }

    func cropToSelectedRectangle() -> Bool {
        commitPendingText()
        guard let selectedRectangleIndex,
              history.strokes.indices.contains(selectedRectangleIndex) else { return false }
        let stroke = history.strokes[selectedRectangleIndex]
        guard stroke.tool == .rectangle, stroke.points.count >= 2 else { return false }
        let first = stroke.points[0]
        let last = stroke.points[1]
        func snap(_ value: CGFloat) -> CGFloat {
            abs(value - value.rounded()) < 0.0000001 ? value.rounded() : value
        }
        let left = snap(min(first.x, last.x) * CGFloat(sourceImage.width))
        let right = snap(max(first.x, last.x) * CGFloat(sourceImage.width))
        let top = snap((1 - max(first.y, last.y)) * CGFloat(sourceImage.height))
        let bottom = snap((1 - min(first.y, last.y)) * CGFloat(sourceImage.height))
        let crop = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            .integral.intersection(CGRect(x: 0, y: 0, width: sourceImage.width, height: sourceImage.height))
        let remainingStrokes = history.strokes.enumerated().compactMap { $0.offset == selectedRectangleIndex ? nil : $0.element }
        guard crop.width >= 3, crop.height >= 3,
              let rendered = try? render(remainingStrokes),
              let cropped = rendered.cropping(to: crop) else { return false }
        logicalSize = CGSize(width: crop.width / CGFloat(sourceImage.width) * logicalSize.width,
                             height: crop.height / CGFloat(sourceImage.height) * logicalSize.height)
        sourceImage = cropped
        history = AnnotationHistory()
        self.selectedRectangleIndex = nil
        refreshSourceCaches()
        return true
    }

    func rotateClockwise() {
        commitPendingText()
        guard let rendered = try? render(history.strokes),
              let rotated = Self.rotatedClockwise(rendered) else { return }
        sourceImage = rotated
        logicalSize = CGSize(width: logicalSize.height, height: logicalSize.width)
        history = AnnotationHistory()
        selectedRectangleIndex = nil
        refreshSourceCaches()
    }

    func addRedactionRegions(_ regions: [CGRect]) {
        for region in regions where region.width > 0 && region.height > 0 {
            history.append(AnnotationStroke(
                tool: .redaction,
                points: [region.origin, CGPoint(x: region.maxX, y: region.maxY)],
                color: AnnotationColor(.black),
                width: 0.002
            ))
        }
        rebuildCache()
    }

    private func refreshSourceCaches() {
        zoomToFit()
        cachedImage = NSImage(cgImage: sourceImage, size: logicalSize)
        mosaicPreview = nil
        onHistoryChanged?(false, false)
        needsDisplay = true
    }

    private static func rotatedClockwise(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: image.height,
            height: image.width,
            bitsPerComponent: image.bitsPerComponent,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(image.width))
        context.rotate(by: -.pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    private func render(_ strokes: [AnnotationStroke]) throws -> CGImage {
        try AnnotationRenderer.render(image: sourceImage, strokes: strokes, pixelation: mosaicPreview?.pixelation)
    }

    private func rebuildCache(excludingTextAt excludedIndex: Int? = nil) {
        let renderStrokes = history.strokes.enumerated().compactMap { index, stroke in
            index == excludedIndex ? nil : stroke
        }
        if let rendered = try? render(renderStrokes) {
            cachedImage = NSImage(cgImage: rendered, size: logicalSize)
        }
        onHistoryChanged?(history.canUndo, history.canRedo)
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    private var fitZoomScale: CGFloat {
        let inset = bounds.insetBy(dx: contentInset, dy: contentInset)
        return max(0.0001, min(inset.width / logicalSize.width, inset.height / logicalSize.height))
    }

    private var imageRect: CGRect {
        let inset = bounds.insetBy(dx: contentInset, dy: contentInset)
        let scale = allowsViewportNavigation ? zoomScale : fitZoomScale
        let size = CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
        let offset = allowsViewportNavigation ? clampedPanOffset(panOffset) : .zero
        return CGRect(x: inset.midX - size.width / 2 + offset.x,
                      y: inset.midY - size.height / 2 + offset.y, width: size.width, height: size.height)
    }

    private func normalizedPoint(_ point: CGPoint) -> CGPoint {
        let rect = imageRect
        return CGPoint(
            x: min(max((point.x - rect.minX) / rect.width, 0), 1),
            y: min(max((point.y - rect.minY) / rect.height, 0), 1)
        )
    }

    private func beginTextEntry(at point: CGPoint, editing index: Int?) {
        let existingStroke = index.flatMap { history.strokes.indices.contains($0) ? history.strokes[$0] : nil }
        let anchor = existingStroke?.points.first ?? normalizedPoint(point)
        let anchorPoint = denormalizedPoint(anchor)
        if let existingStroke {
            isSynchronizingTextStyle = true
            annotationColor = existingStroke.color.nsColor
            brushPixelWidth = brushWidth(forTextStroke: existingStroke)
            isSynchronizingTextStyle = false
        }
        let fontSize = textFontPointSize(forBrushWidth: brushPixelWidth) * textDisplayScale
        let existingText = existingStroke?.text ?? ""
        let measuredWidth = (existingText as NSString).size(
            withAttributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .medium)]
        ).width
        let availableWidth = max(80, min(imageRect.maxX, bounds.maxX) - anchorPoint.x)
        let fieldWidth = min(280, availableWidth, max(120, measuredWidth + 34))
        let field = AnnotationTextField(frame: CGRect(
            x: anchorPoint.x,
            y: min(max(anchorPoint.y - 7, max(imageRect.minY, bounds.minY)), min(imageRect.maxY, bounds.maxY) - fontSize - 12),
            width: fieldWidth,
            height: fontSize + 12
        ))
        field.stringValue = existingText
        field.font = .systemFont(ofSize: fontSize, weight: .medium)
        field.textColor = annotationColor
        field.delegate = self
        field.target = self
        field.action = #selector(commitTextField(_:))
        field.onEmptyDoubleClick = { [weak self] in
            self?.cancelPendingText()
            self?.onDoubleClick?()
        }
        activeTextAnchor = anchor
        activeTextIndex = index
        activeTextField = field
        addSubview(field)
        rebuildCache(excludingTextAt: index)
        window?.makeFirstResponder(field)
        if index != nil {
            field.currentEditor()?.selectAll(nil)
        }
    }

    @objc private func commitTextField(_ sender: NSTextField) {
        commitPendingText()
        window?.makeFirstResponder(self)
    }

    private func cancelPendingText() {
        guard let field = activeTextField else { return }
        activeTextField = nil
        activeTextAnchor = nil
        activeTextIndex = nil
        field.delegate = nil
        field.removeFromSuperview()
        rebuildCache()
        window?.makeFirstResponder(self)
    }

    private func beginTextDrag(at point: CGPoint, index: Int) {
        guard history.strokes.indices.contains(index) else { return }
        let stroke = history.strokes[index]
        textDragIndex = index
        textDragStartPoint = point
        textDragOriginalStroke = stroke
        textDragPreviewStroke = stroke
        textDragDidMove = false
        rebuildCache(excludingTextAt: index)
        NSCursor.closedHand.set()
    }

    private func updateTextDrag(to point: CGPoint) {
        guard let startPoint = textDragStartPoint,
              let original = textDragOriginalStroke,
              let originalAnchor = original.points.first else { return }
        let rect = imageRect
        let originalDisplayPoint = denormalizedPoint(originalAnchor)
        let originalBounds = textBounds(for: original, in: rect)
        let proposed = CGPoint(
            x: originalDisplayPoint.x + point.x - startPoint.x,
            y: originalDisplayPoint.y + point.y - startPoint.y
        )
        let minimumY = rect.minY + 3
        let maximumX = max(rect.minX, rect.maxX - originalBounds.width)
        let maximumY = max(minimumY, rect.maxY - originalBounds.height + 3)
        let clamped = CGPoint(
            x: min(max(proposed.x, rect.minX), maximumX),
            y: min(max(proposed.y, minimumY), maximumY)
        )
        var preview = original
        preview.points[0] = normalizedPoint(clamped)
        textDragPreviewStroke = preview
        textDragDidMove = hypot(point.x - startPoint.x, point.y - startPoint.y) >= 1
        needsDisplay = true
    }

    private func finishTextDrag(commit: Bool) {
        guard let index = textDragIndex else { return }
        let preview = textDragPreviewStroke
        let shouldCommit = commit && textDragDidMove
        textDragIndex = nil
        textDragStartPoint = nil
        textDragOriginalStroke = nil
        textDragPreviewStroke = nil
        textDragDidMove = false
        if shouldCommit, let preview, history.strokes.indices.contains(index) {
            history.replace(at: index, with: preview)
        }
        rebuildCache()
        selectText(at: history.strokes.indices.contains(index) ? index : nil)
        NSCursor.openHand.set()
    }

    private func beginRectangleDrag(at point: CGPoint, index: Int) {
        guard history.strokes.indices.contains(index) else { return }
        let stroke = history.strokes[index]
        selectedRectangleIndex = index
        rectangleDragIndex = index
        rectangleDragStartPoint = point
        rectangleDragOriginalStroke = stroke
        rectangleDragPreviewStroke = stroke
        rectangleDragDidMove = false
        rebuildCache(excludingTextAt: index)
        notifySelectedAnnotationStyle(at: index)
        NSCursor.closedHand.set()
    }

    private func activateEditableStroke(at point: CGPoint, index: Int) {
        guard history.strokes.indices.contains(index) else { return }
        let selectedTool = history.strokes[index].tool
        if tool != selectedTool { tool = selectedTool }
        beginRectangleDrag(at: point, index: index)
    }

    private func updateRectangleDrag(to point: CGPoint) {
        guard let startPoint = rectangleDragStartPoint,
              let original = rectangleDragOriginalStroke,
              original.points.count >= 2 else { return }
        let rect = imageRect
        let proposedDX = (point.x - startPoint.x) / rect.width
        let proposedDY = (point.y - startPoint.y) / rect.height
        let minX = original.points.map(\.x).min() ?? 0
        let maxX = original.points.map(\.x).max() ?? 1
        let minY = original.points.map(\.y).min() ?? 0
        let maxY = original.points.map(\.y).max() ?? 1
        let dx = min(max(proposedDX, -minX), 1 - maxX)
        let dy = min(max(proposedDY, -minY), 1 - maxY)
        var preview = original
        preview.points = original.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        rectangleDragPreviewStroke = preview
        rectangleDragDidMove = hypot(point.x - startPoint.x, point.y - startPoint.y) >= 1
        needsDisplay = true
    }

    private func finishRectangleDrag(commit: Bool) {
        guard let index = rectangleDragIndex else { return }
        let preview = rectangleDragPreviewStroke
        let shouldCommit = commit && rectangleDragDidMove
        rectangleDragIndex = nil
        rectangleDragStartPoint = nil
        rectangleDragOriginalStroke = nil
        rectangleDragPreviewStroke = nil
        rectangleDragDidMove = false
        if shouldCommit, let preview, history.strokes.indices.contains(index) {
            history.replace(at: index, with: preview)
        }
        selectedRectangleIndex = history.strokes.indices.contains(index) ? index : nil
        rebuildCache()
        notifySelectedAnnotationStyle(at: selectedRectangleIndex)
        NSCursor.openHand.set()
    }

    private func applyCurrentStyleToSelectedAnnotation() {
        guard !isSynchronizingTextStyle,
              tool != .text,
              let selectedRectangleIndex,
              history.strokes.indices.contains(selectedRectangleIndex),
              history.strokes[selectedRectangleIndex].tool == tool,
              supportsDirectEditing(tool) else { return }
        var stroke = history.strokes[selectedRectangleIndex]
        stroke.color = AnnotationColor(annotationColor)
        stroke.width = brushPixelWidth / CGFloat(max(1, min(sourceImage.width, sourceImage.height)))
        history.replace(at: selectedRectangleIndex, with: stroke)
        rebuildCache()
    }

    private func applyCurrentStyleToSelectedText() {
        guard !isSynchronizingTextStyle else { return }
        if let field = activeTextField {
            field.textColor = annotationColor
            field.font = .systemFont(
                ofSize: textFontPointSize(forBrushWidth: brushPixelWidth) * textDisplayScale,
                weight: .medium
            )
            return
        }
        guard tool == .text,
              let selectedTextIndex,
              history.strokes.indices.contains(selectedTextIndex),
              history.strokes[selectedTextIndex].tool == .text else { return }
        var stroke = history.strokes[selectedTextIndex]
        stroke.color = AnnotationColor(annotationColor)
        stroke.width = normalizedTextWidth(forBrushWidth: brushPixelWidth)
        history.replace(at: selectedTextIndex, with: stroke)
        rebuildCache()
    }

    private func selectText(at index: Int?) {
        selectedTextIndex = index
        guard let index, history.strokes.indices.contains(index) else {
            needsDisplay = true
            return
        }
        let stroke = history.strokes[index]
        let selectedBrushWidth = brushWidth(forTextStroke: stroke)
        isSynchronizingTextStyle = true
        annotationColor = stroke.color.nsColor
        brushPixelWidth = selectedBrushWidth
        isSynchronizingTextStyle = false
        onSelectedTextStyleChanged?(stroke.color.nsColor, selectedBrushWidth)
        needsDisplay = true
    }

    private func textStrokeIndex(at point: CGPoint) -> Int? {
        for index in history.strokes.indices.reversed() {
            let stroke = history.strokes[index]
            guard stroke.tool == .text else { continue }
            if textBounds(for: stroke, in: imageRect).insetBy(dx: -6, dy: -6).contains(point) {
                return index
            }
        }
        return nil
    }

    private func textBounds(for stroke: AnnotationStroke, in rect: CGRect) -> CGRect {
        guard let anchor = stroke.points.first else { return .zero }
        let text = stroke.text ?? ""
        let fontSize = textFontPointSize(for: stroke) * textDisplayScale
        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let size = (text as NSString).size(withAttributes: [.font: font])
        return CGRect(
            x: rect.minX + anchor.x * rect.width,
            y: rect.minY + anchor.y * rect.height - 3,
            width: max(12, size.width),
            height: max(fontSize, size.height) + 6
        )
    }

    private func drawTextSelection(for stroke: AnnotationStroke, in rect: CGRect) {
        let selectionRect = textBounds(for: stroke, in: rect).insetBy(dx: -5, dy: -4)
        let path = NSBezierPath(roundedRect: selectionRect, xRadius: 5, yRadius: 5)
        NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.5
        path.setLineDash([4, 3], count: 2, phase: 0)
        path.stroke()
    }

    private func editableStrokeIndex(at point: CGPoint) -> Int? {
        for index in history.strokes.indices.reversed() {
            let stroke = history.strokes[index]
            guard supportsDirectEditing(stroke.tool) else { continue }
            if hitTest(stroke, at: point, in: imageRect) {
                return index
            }
        }
        return nil
    }

    private func annotationBounds(for stroke: AnnotationStroke, in rect: CGRect) -> CGRect {
        let points = stroke.points.map { point in
            CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
        }
        guard let first = points.first else { return .zero }
        if stroke.tool == .arrow, let last = points.last {
            let lineWidth = max(1, stroke.width * min(rect.width, rect.height))
            let path = points.count > 2
                ? AnnotationGeometry.gestureArrowPath(points: points, lineWidth: lineWidth)
                : AnnotationGeometry.taperedArrowPath(from: first, to: last, lineWidth: lineWidth)
            return path.boundingBoxOfPath
        }
        let minX = points.map(\.x).min() ?? first.x
        let maxX = points.map(\.x).max() ?? first.x
        let minY = points.map(\.y).min() ?? first.y
        let maxY = points.map(\.y).max() ?? first.y
        return CGRect(
            x: minX,
            y: minY,
            width: max(1, maxX - minX),
            height: max(1, maxY - minY)
        )
    }

    private func drawAnnotationSelection(for stroke: AnnotationStroke, in rect: CGRect) {
        let selectionRect = annotationBounds(for: stroke, in: rect).insetBy(dx: -5, dy: -5)
        let path = NSBezierPath(roundedRect: selectionRect, xRadius: 4, yRadius: 4)
        NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.5
        path.setLineDash([4, 3], count: 2, phase: 0)
        path.stroke()
    }

    private func hitTest(_ stroke: AnnotationStroke, at point: CGPoint, in rect: CGRect) -> Bool {
        switch stroke.tool {
        case .rectangle, .ellipse, .highlight, .number:
            return annotationBounds(for: stroke, in: rect).insetBy(dx: -7, dy: -7).contains(point)
        case .arrow:
            let displayPoints = stroke.points.map { strokePoint in
                CGPoint(x: rect.minX + strokePoint.x * rect.width, y: rect.minY + strokePoint.y * rect.height)
            }
            guard let first = displayPoints.first, let last = displayPoints.last else { return false }
            let lineWidth = max(1, stroke.width * min(rect.width, rect.height))
            let arrowPath = displayPoints.count > 2
                ? AnnotationGeometry.gestureArrowPath(points: displayPoints, lineWidth: lineWidth)
                : AnnotationGeometry.taperedArrowPath(from: first, to: last, lineWidth: lineWidth)
            let hitPath = arrowPath.copy(
                strokingWithWidth: 10,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 10
            )
            return arrowPath.contains(point) || hitPath.contains(point)
        case .pen, .mosaic, .line, .ruler:
            let displayPoints = stroke.points.map { strokePoint in
                CGPoint(x: rect.minX + strokePoint.x * rect.width, y: rect.minY + strokePoint.y * rect.height)
            }
            let tolerance = max(7, stroke.width * min(rect.width, rect.height) / 2 + 4)
            if displayPoints.count == 1 {
                return hypot(point.x - displayPoints[0].x, point.y - displayPoints[0].y) <= tolerance
            }
            for index in 0..<(displayPoints.count - 1) {
                if distance(from: point, toSegmentFrom: displayPoints[index], to: displayPoints[index + 1]) <= tolerance {
                    return true
                }
            }
            return false
        case .text, .ocr, .redaction:
            return false
        }
    }

    private func distance(from point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let projection = min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared, 0), 1)
        let nearest = CGPoint(x: start.x + projection * dx, y: start.y + projection * dy)
        return hypot(point.x - nearest.x, point.y - nearest.y)
    }

    private func supportsDirectEditing(_ tool: AnnotationTool) -> Bool {
        switch tool {
        case .mosaic, .pen, .rectangle, .highlight, .arrow, .ellipse, .line, .number, .ruler:
            return true
        case .text, .ocr, .redaction:
            return false
        }
    }

    private func notifySelectedAnnotationStyle(at index: Int?) {
        guard let index,
              history.strokes.indices.contains(index) else { return }
        let stroke = history.strokes[index]
        let selectedWidth = stroke.width * CGFloat(max(1, min(sourceImage.width, sourceImage.height)))
        isSynchronizingTextStyle = true
        annotationColor = stroke.color.nsColor
        brushPixelWidth = selectedWidth
        isSynchronizingTextStyle = false
        if stroke.tool == .arrow {
            arrowDrawingMode = AnnotationArrowMode.mode(for: stroke)
            onSelectedArrowModeChanged?(arrowDrawingMode)
        }
        onSelectedAnnotationStyleChanged?(stroke.tool, stroke.color.nsColor, selectedWidth)
    }

    private func drawTextPreview(_ stroke: AnnotationStroke, in rect: CGRect) {
        guard let anchor = stroke.points.first,
              let text = stroke.text,
              !text.isEmpty else { return }
        let point = CGPoint(x: rect.minX + anchor.x * rect.width, y: rect.minY + anchor.y * rect.height)
        (text as NSString).draw(
            at: point,
            withAttributes: [
                .font: NSFont.systemFont(ofSize: textFontPointSize(for: stroke) * textDisplayScale, weight: .medium),
                .foregroundColor: stroke.color.nsColor
            ]
        )
    }

    private func denormalizedPoint(_ point: CGPoint) -> CGPoint {
        let rect = imageRect
        return CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
    }

    private var sourcePointScale: CGFloat {
        let scaleX = CGFloat(sourceImage.width) / max(1, logicalSize.width)
        let scaleY = CGFloat(sourceImage.height) / max(1, logicalSize.height)
        return max(1, min(scaleX, scaleY))
    }

    private var textDisplayScale: CGFloat { allowsViewportNavigation ? zoomScale : 1 }

    private func textFontPointSize(forBrushWidth width: CGFloat) -> CGFloat {
        max(14, width * 2)
    }

    private func normalizedTextWidth(forBrushWidth width: CGFloat) -> CGFloat {
        let fontPixels = textFontPointSize(forBrushWidth: width) * sourcePointScale
        return fontPixels / CGFloat(max(1, min(sourceImage.width, sourceImage.height)))
    }

    private func textFontPointSize(for stroke: AnnotationStroke) -> CGFloat {
        stroke.width * CGFloat(max(1, min(sourceImage.width, sourceImage.height))) / sourcePointScale
    }

    private func brushWidth(forTextStroke stroke: AnnotationStroke) -> CGFloat {
        max(2, min(36, textFontPointSize(for: stroke) / 2))
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitPendingText()
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelPendingText()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitPendingText()
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    private func commitOCRSelection(_ stroke: AnnotationStroke) {
        guard let cropped = croppedSourceImage(for: stroke) else { return }
        var pending = stroke
        pending.text = L10n.text("annotation.ocr.pending")
        history.append(pending)
        let pendingIndex = history.strokes.count - 1
        rebuildCache()

        let source = OCRSourceImage(image: cropped)
        Task.detached { [weak self] in
            let recognizedText: String
            do {
                let recognized = try await InteractiveOCRService.recognizeText(in: source.image)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                recognizedText = recognized.isEmpty ? L10n.text("annotation.ocr.empty") : recognized
            } catch {
                recognizedText = L10n.text("annotation.ocr.failed")
            }
            await MainActor.run {
                guard let self,
                      self.history.strokes.indices.contains(pendingIndex),
                      self.history.strokes[pendingIndex] == pending else { return }
                var recognized = pending
                recognized.text = recognizedText
                self.history.replace(at: pendingIndex, with: recognized)
                self.rebuildCache()
            }
        }
    }

    private func croppedSourceImage(for stroke: AnnotationStroke) -> CGImage? {
        guard stroke.points.count >= 2 else { return nil }
        let first = stroke.points[0]
        let last = stroke.points[1]
        let crop = CGRect(
            x: min(first.x, last.x) * CGFloat(sourceImage.width),
            y: min(first.y, last.y) * CGFloat(sourceImage.height),
            width: abs(last.x - first.x) * CGFloat(sourceImage.width),
            height: abs(last.y - first.y) * CGFloat(sourceImage.height)
        ).integral.intersection(CGRect(x: 0, y: 0, width: sourceImage.width, height: sourceImage.height))
        guard crop.width >= 2, crop.height >= 2 else { return nil }
        return sourceImage.cropping(to: crop)
    }

    private func drawPreview(_ stroke: AnnotationStroke, in rect: CGRect) {
        let points = stroke.points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        guard let first = points.first else { return }
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = max(1, stroke.width * min(rect.width, rect.height))
        if stroke.tool == .mosaic, mosaicPreview == nil {
            mosaicPreview = AnnotationRenderer.Pixelation(source: sourceImage).map {
                ($0, NSImage(cgImage: $0.bitmap, size: logicalSize))
            }
        }
        if stroke.tool == .mosaic, let pixelatedPreviewImage = mosaicPreview?.image,
           let context = NSGraphicsContext.current?.cgContext {
            // 用当前未提交笔迹作为 clip，鼠标移动时直接露出像素化底图。
            context.saveGState()
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(path.lineWidth)
            context.beginPath()
            context.move(to: first)
            points.dropFirst().forEach { context.addLine(to: $0) }
            if points.count == 1 { context.addLine(to: first) }
            context.replacePathWithStrokedPath()
            context.clip()
            pixelatedPreviewImage.draw(
                in: rect,
                from: .zero,
                operation: .copy,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.none]
            )
            context.restoreGState()
            return
        }
        stroke.color.nsColor.setStroke()
        path.move(to: first)
        if stroke.tool == .rectangle || stroke.tool == .highlight || stroke.tool == .ocr || stroke.tool == .ellipse || stroke.tool == .redaction,
           let last = points.last {
            let box = CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))
            if stroke.tool == .highlight {
                stroke.color.nsColor.withAlphaComponent(0.28).setFill()
                box.fill()
            } else if stroke.tool == .ocr {
                NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
                NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
                NSColor.controlAccentColor.setStroke()
                let border = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
                border.lineWidth = 1.5
                border.setLineDash([4, 3], count: 2, phase: 0)
                border.stroke()
            } else if stroke.tool == .ellipse {
                stroke.color.nsColor.setStroke()
                NSBezierPath(ovalIn: box).stroke()
            } else if stroke.tool == .redaction {
                NSColor.black.setFill()
                box.integral.fill()
            } else {
                NSBezierPath(rect: box).stroke()
            }
        } else if stroke.tool == .arrow, let last = points.last {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let arrowPath = points.count > 2
                ? AnnotationGeometry.gestureArrowPath(points: points, lineWidth: path.lineWidth)
                : AnnotationGeometry.taperedArrowPath(from: first, to: last, lineWidth: path.lineWidth)
            context.saveGState()
            context.setFillColor(stroke.color.cgColor)
            context.addPath(arrowPath)
            context.fillPath()
            context.restoreGState()
        } else if stroke.tool == .ruler, let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.minY)
            AnnotationRenderer.drawRuler(stroke, in: context, bounds: CGRect(origin: .zero, size: rect.size))
            context.restoreGState()
        } else if stroke.tool == .line, let last = points.last {
            path.line(to: last)
            path.stroke()
        } else if stroke.tool == .number {
            let radius = max(10, path.lineWidth)
            stroke.color.nsColor.setFill()
            NSBezierPath(ovalIn: CGRect(x: first.x - radius, y: first.y - radius, width: radius * 2, height: radius * 2)).fill()
        } else if stroke.tool != .text {
            points.dropFirst().forEach { path.line(to: $0) }
            path.stroke()
        }
    }
}

extension NSImage {
    var cgImageValue: CGImage? {
        var rect = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
