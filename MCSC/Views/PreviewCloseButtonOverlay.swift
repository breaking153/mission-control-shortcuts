import Cocoa
import Symbols

/// Protocol governing the Mission Control close/action button overlay.
@MainActor
protocol PreviewCloseButtonOverlayProtocol: FloatingOverlayProtocol {
    var currentAXRect: CGRect { get }
    var buttonScale: CGFloat { get set }
    var isRelocated: Bool { get }
    func action(at point: CGPoint) -> PreviewCloseButtonOverlay.Mode?
    func buttonFrame(at point: CGPoint) -> CGRect?
    func setHovered(at point: CGPoint?)
    func show(for previewFrame: CGRect, closeButtonFrame: CGRect?, mode: PreviewCloseButtonOverlay.Mode)
    func show(for previewFrame: CGRect, closeButtonFrame: CGRect?, avoiding covers: [CGRect],
              mode: PreviewCloseButtonOverlay.Mode)
    func show(at windowBounds: CGRect, mode: PreviewCloseButtonOverlay.Mode)
    func setMode(_ mode: PreviewCloseButtonOverlay.Mode)
    func setHovered(_ isHovered: Bool)
    func setLongPressing(_ isPressed: Bool)
}

extension PreviewCloseButtonOverlayProtocol {
    var buttonScale: CGFloat {
        get { 1.25 } set {}
    }

    var isRelocated: Bool { false }

    func action(at point: CGPoint) -> PreviewCloseButtonOverlay.Mode? {
        currentAXRect.contains(point) ? .close : nil
    }

    func buttonFrame(at point: CGPoint) -> CGRect? {
        currentAXRect.contains(point) ? currentAXRect : nil
    }

    func setHovered(at point: CGPoint?) {
        setHovered(point != nil)
    }

    func setLongPressing(_: Bool) {}
    func show(for previewFrame: CGRect, mode: PreviewCloseButtonOverlay.Mode = .close) {
        show(for: previewFrame, closeButtonFrame: nil, mode: mode)
    }

    func show(for previewFrame: CGRect, closeButtonFrame: CGRect?, avoiding _: [CGRect],
              mode: PreviewCloseButtonOverlay.Mode) {
        show(for: previewFrame, closeButtonFrame: closeButtonFrame, mode: mode)
    }

    func show(at windowBounds: CGRect) {
        show(at: windowBounds, mode: .close)
    }
}

/// A lightweight, floating overlay panel that anchors an action button
/// (`xmark.circle.fill` for Close, `minus.circle.fill` for Minimize, and a
/// purple `xmark.circle.fill` with a white cross for Force Quit) cleanly
/// aligned to Mission Control window preview cards.
@MainActor
final class PreviewCloseButtonOverlay: PreviewCloseButtonOverlayProtocol {
    /// The action the hover button represents, plus its visual treatment.
    ///
    /// Data-driven like `CursorFeedbackOverlay.Mode`: adding a new action is a
    /// `case` plus its descriptors (symbol name, accessibility label, palette).
    /// `CaseIterable` lets tests enumerate every mode to prove each renders.
    enum Mode: CaseIterable {
        case close
        case minimize
        case quit
        case fullscreen
        case eject

        /// SF Symbol name rendered by `NSImage(systemSymbolName:)`.
        var symbolName: String {
            switch self {
            case .close: "xmark.circle.fill"
            case .minimize: "minus.circle.fill"
            case .quit: "xmark.circle.fill"
            case .fullscreen: "arrow.down.left.and.arrow.up.right.circle.fill"
            case .eject: "eject.circle.fill"
            }
        }

        /// Accessibility description of the action the symbol represents.
        var accessibilityDescription: String {
            switch self {
            case .close: "Tap to Close Window; Hold 0.75 Seconds to Quit Application"
            case .minimize: "Minimize Window"
            case .quit: "Force Quit"
            case .fullscreen: "Toggle Fullscreen"
            case .eject: "Eject Volume"
            }
        }

        /// Tint palette painted through the symbol. `nil` keeps the system
        /// multicolor default.
        var paletteColors: [NSColor]? {
            switch self {
            case .close: nil
            case .minimize: [.black, .systemYellow]
            case .quit: [.white, .systemPurple]
            case .fullscreen: [.black, .systemGreen]
            case .eject: [.white, .systemOrange]
            }
        }
    }

    static let buttonDimension: CGFloat = 32.0

    private var panel: NSPanel?
    private var buttonView: CloseButtonView?
    private var actionViews: [CloseButtonView] = []
    private var isVertical = false
    var buttonScale: CGFloat = 1.25 {
        didSet {
            buttonScale = MissionControlWindowButtonLayout(scale: buttonScale).scale
            guard buttonScale != oldValue else { return }
            releasePanel()
        }
    }

    private var layout: MissionControlWindowButtonLayout {
        .init(scale: buttonScale, isVertical: isVertical)
    }

    var isVisible: Bool {
        guard let panel else { return false }
        return panel.isVisible && panel.isOnActiveSpace
    }

    private func releasePanel() {
        hide()
        panel?.close()
        panel = nil
        buttonView = nil
        actionViews.removeAll()
    }

    private var currentAnchorOrigin: CGPoint = .zero

    /// The injected animation backend (zero-overhead CoreAnimation or native
    /// Apple Symbol Effects), chosen once at startup and shared with the other
    /// overlays so the same domain concept has one representation.
    let strategy: OverlayAnimationStrategy

    init(strategy: OverlayAnimationStrategy? = nil) {
        self.strategy = strategy ?? OptimizedOverlayAnimationStrategy()
        // Panel creation is deferred to the first show() call so no
        // layer-backed NSPanel (and its GPU/IOSurface buffers) exists
        // until the feature is actually used.
    }

    private func setupPanel() {
        let panel = OverlayPanelFactory.createPanel(
            contentRect: NSRect(origin: .zero, size: layout.size), ignoresMouseEvents: false
        )
        panel.animationBehavior = .none
        let content = NSView(frame: NSRect(origin: .zero, size: layout.size))
        for button in MissionControlWindowButton.allCases {
            var visualFrame = layout.visualFrame(for: button)
            visualFrame.origin.y = layout.size.height - visualFrame.maxY
            let view = CloseButtonView(frame: visualFrame, strategy: strategy)
            switch button {
            case .close: buttonView = view
            case .minimize: view.setMode(.minimize)
            case .fullscreen: view.setMode(.fullscreen)
            }
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.button)
            view.setAccessibilityIdentifier("mcsc.previewButton.\(button)")
            view.setAccessibilityLabel(view.currentMode.accessibilityDescription)
            content.addSubview(view)
            actionViews.append(view)
        }
        panel.contentView = content
        self.panel = panel
    }

    /// Current button bounding box in AX/Quartz coordinates (for hit testing).
    private(set) var currentAXRect: CGRect = .zero
    private(set) var isRelocated = false

    func show(for previewFrame: CGRect, closeButtonFrame: CGRect? = nil, mode: Mode = .close) {
        show(for: previewFrame, closeButtonFrame: closeButtonFrame, avoiding: [], mode: mode)
    }

    /// Keeps the native corner when clear and relocates the whole hit area when a thumbnail covers it.
    func show(for previewFrame: CGRect, closeButtonFrame: CGRect?, avoiding covers: [CGRect], mode: Mode) {
        let primaryHeight = ScreenGeometry.primaryScreenHeight
        let anchor = closeButtonFrame.flatMap { $0.isEmpty ? nil : CGPoint(x: $0.midX, y: $0.midY) }
            ?? CGPoint(x: previewFrame.minX, y: previewFrame.minY)
        let center = CGPoint(x: previewFrame.midX, y: previewFrame.midY)
        guard let screen = ScreenGeometry.screenContaining(axPoint: center),
              let placement = MissionControlWindowButtonLayout.placement(
                  scale: buttonScale, anchor: anchor, preview: previewFrame,
                  screen: ScreenGeometry.axBounds(for: screen), avoiding: covers
              ) else {
            hide()
            return
        }

        // WindowServer can leave a retained all-Spaces panel assigned only to
        // older desktops after Spaces/fullscreen changes. AppKit still reports
        // isVisible, and ordering it forward cannot repair that assignment.
        if let panel, !panel.isOnActiveSpace {
            AppLogger.missionControl.info("Recreating preview controls missing from the active Space")
            releasePanel()
        }
        if isVertical != placement.layout.isVertical {
            isVertical = placement.layout.isVertical
            releasePanel()
        }
        // Lazily create the panel on first use so no GPU-backed layer
        // tree exists until the feature is actually triggered.
        if panel == nil {
            setupPanel()
        }
        guard let panel else { return }

        let frame = placement.frame
        isRelocated = frame != MissionControlWindowButtonLayout(scale: buttonScale)
            .panelFrame(anchor: anchor, screen: ScreenGeometry.axBounds(for: screen))
        let targetRect = NSRect(
            x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height
        )
        currentAXRect = frame

        let isNewOrigin = !targetRect.origin.equalTo(currentAnchorOrigin)
        currentAnchorOrigin = targetRect.origin

        panel.setFrame(targetRect, display: true)
        buttonView?.setMode(mode, animated: false)

        let wasVisible = isVisible
        panel.orderFrontRegardless()
        if !wasVisible {
            for view in actionViews {
                strategy.applyAppear(on: view, imageView: view.imageView)
            }
        } else if isNewOrigin {
            for view in actionViews {
                strategy.applyRelocationAppearance(on: view, imageView: view.imageView)
            }
        }
    }

    func buttonFrame(at point: CGPoint) -> CGRect? {
        guard isVisible,
              let button = layout.button(at: CGPoint(x: point.x - currentAXRect.minX, y: point.y - currentAXRect.minY))
        else { return nil }
        return layout.hitFrame(for: button).offsetBy(dx: currentAXRect.minX, dy: currentAXRect.minY)
    }

    func action(at point: CGPoint) -> Mode? {
        guard isVisible,
              let button = layout.button(at: CGPoint(x: point.x - currentAXRect.minX, y: point.y - currentAXRect.minY))
        else { return nil }
        switch button {
        case .close: return buttonView?.currentMode ?? .close
        case .minimize: return .minimize
        case .fullscreen: return .fullscreen
        }
    }

    func setHovered(at point: CGPoint?) {
        let hovered = point.flatMap {
            layout.button(at: CGPoint(x: $0.x - currentAXRect.minX, y: $0.y - currentAXRect.minY))
        }
        for button in MissionControlWindowButton.allCases where actionViews.indices.contains(button.rawValue) {
            actionViews[button.rawValue].setHovered(button == hovered)
        }
    }

    /// Positions and displays the close button overlay for a window/preview frame.
    func show(at windowBounds: CGRect, mode: Mode = .close) {
        show(for: windowBounds, closeButtonFrame: nil, mode: mode)
    }

    func setMode(_ mode: Mode) {
        buttonView?.setMode(mode, animated: true)
        buttonView?.setAccessibilityLabel(mode.accessibilityDescription)
    }

    /// Reflects mouse-over state on the anchor button with a scale animation.
    /// Driven by the service's input event tap (AppKit tracking areas don't
    /// fire while this app is inactive behind Mission Control).
    func setHovered(_ isHovered: Bool) {
        if isHovered {
            buttonView?.setHovered(true)
        } else {
            for view in actionViews {
                view.setHovered(false)
            }
        }
    }

    func setLongPressing(_ isPressed: Bool) {
        buttonView?.setLongPressing(isPressed)
    }

    /// Hides the overlay panel.
    func hide() {
        buttonView?.resetPressFeedback()
        panel?.orderOut(nil)
        currentAnchorOrigin = .zero
        currentAXRect = .zero
        isRelocated = false
    }
}

// MARK: - CloseButtonView

@MainActor
final class CloseButtonView: NSView {
    /// Exposed (read-only) so the owning overlay can pass it to strategy calls
    /// that animate the symbol rather than the container layer.
    let imageView = NSImageView()
    private(set) var isHovered = false
    private(set) var currentMode: PreviewCloseButtonOverlay.Mode = .close
    private let strategy: OverlayAnimationStrategy
    private var pressFeedback: CloseButtonPressFeedback?

    init(frame frameRect: NSRect, strategy: OverlayAnimationStrategy) {
        self.strategy = strategy
        super.init(frame: frameRect)
        wantsLayer = true
        setupImageView()
    }

    private var colorChangeObserver: (any NSObjectProtocol)?

    deinit {
        if let colorChangeObserver {
            NotificationCenter.default.removeObserver(colorChangeObserver)
        }
    }

    /// Cache of rendered action symbols, keyed by mode. Populated lazily so
    /// each symbol is rasterized at most once and reused across hovers.
    private var imageCache: [PreviewCloseButtonOverlay.Mode: NSImage] = [:]

    /// Returns the cached — or freshly rendered — symbol image for `mode`.
    private func image(for mode: PreviewCloseButtonOverlay.Mode) -> NSImage? {
        if let cached = imageCache[mode] {
            return cached
        }
        guard let image = makeSymbolImage(for: mode) else { return nil }
        imageCache[mode] = image
        return image
    }

    /// Builds the SF Symbol image for `mode`: semibold 24 pt, tinted with the
    /// mode's palette (or the system multicolor default).
    private func makeSymbolImage(for mode: PreviewCloseButtonOverlay.Mode) -> NSImage? {
        SymbolImageFactory.make(
            symbolName: mode.symbolName,
            description: mode.accessibilityDescription,
            paletteColors: mode.paletteColors
        )
    }

    override init(frame frameRect: NSRect) {
        self.strategy = OptimizedOverlayAnimationStrategy()
        super.init(frame: frameRect)
        wantsLayer = true
        setupImageView()
    }

    required init?(coder: NSCoder) {
        self.strategy = OptimizedOverlayAnimationStrategy()
        super.init(coder: coder)
        wantsLayer = true
        setupImageView()
    }

    private func setupImageView() {
        wantsLayer = true
        layer?.cornerRadius = bounds.width / 2.0
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.25
        layer?.shadowRadius = 4.0
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        // Explicit shadow path eliminates offscreen CoreAnimation render passes
        layer?.shadowPath = CGPath(ellipseIn: bounds, transform: nil)

        // On macOS 27+, apply Liquid Glass dynamic backdrop with interactive responsiveness
        if #available(macOS 27.0, *),
           let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glassView = glassClass.init(frame: bounds)
            glassView.wantsLayer = true
            glassView.layer?.cornerRadius = bounds.width / 2.0
            glassView.layer?.cornerCurve = .continuous
            glassView.layer?.masksToBounds = true
            glassView.autoresizingMask = [.width, .height]
            glassView.setValue(true, forKey: "effectIsInteractive")
            addSubview(glassView)
        }

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.image = image(for: .close)

        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: bounds.width * 0.875),
            imageView.heightAnchor.constraint(equalToConstant: bounds.height * 0.875)
        ])

        colorChangeObserver = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.imageCache.removeAll()
            }
        }
    }

    func setMode(_ mode: PreviewCloseButtonOverlay.Mode, animated: Bool = false) {
        guard mode != currentMode else { return }
        currentMode = mode
        guard let image = image(for: mode) else { return }

        if animated {
            strategy.applyModeChange(to: image, on: imageView)
        } else {
            imageView.image = image
        }
    }

    /// Cleans up symbol effects and image cache.
    func reset() {
        resetPressFeedback()
        imageView.removeAllSymbolEffects(animated: false)
        imageView.layer?.removeAllAnimations()
        layer?.removeAllAnimations()
        imageCache.removeAll()
    }

    // MARK: - Hover State (driven by MissionControlHoverService event tap)

    func setLongPressing(_ isPressed: Bool) {
        if isPressed {
            imageView.removeAllSymbolEffects(animated: false)
            if pressFeedback == nil {
                pressFeedback = CloseButtonPressFeedback(container: self, imageView: imageView)
            }
            pressFeedback?.start(duration: MissionControlCloseButtonPress.holdDuration,
                                 delay: MissionControlCloseButtonPress.tapDuration)
        } else {
            pressFeedback?.release()
        }
    }

    func resetPressFeedback() {
        pressFeedback?.reset()
    }

    /// Scales the button up while the cursor is over it and back to resting
    /// size when it leaves.
    func setHovered(_ hovered: Bool) {
        guard hovered != isHovered else { return }
        isHovered = hovered
        strategy.applyHover(on: self, hovered: hovered)
    }
}
