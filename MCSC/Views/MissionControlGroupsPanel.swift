import Cocoa

/// Expands the existing label panel in place. It does not create or activate a
/// second window, or change the native Mission Control canvas and its input.
@MainActor
final class MissionControlGroupsPanel {
    let panel: NSPanel
    let badge: NSView
    let root = GroupedOverviewCanvas()
    var gallery: NSVisualEffectView?
    private var backdrop: NSVisualEffectView?
    var galleryRegions: [Region] = []
    var images: [CGWindowID: NSImageView] = [:]
    var captureTask: Task<Void, Never>?
    var previewPage = 0
    var pageLimit = 0
    var lastScrollTime: CFTimeInterval = 0
    var highlightedTile: NSView?
    private var screenBounds: CGRect
    private var badgeFrame: CGRect
    private let hoveredWindowID: CGWindowID?
    private var otherCards: [CGRect]
    private var panelFrame: CGRect = .zero
    var galleryFrame: CGRect = .zero
    var availableGalleryWidth: CGFloat {
        min(1000, screenBounds.width - 20)
    }

    var group: MissionControlWindowGroup

    struct Region {
        let rect: CGRect
        let hit: MissionControlGroupHit
        var tile: NSView?
    }

    init(group: MissionControlWindowGroup, panel: NSPanel, badge: NSView, badgeFrame: CGRect, screenBounds: CGRect,
         hoveredWindowID: CGWindowID?, otherCards: [CGRect]) {
        self.group = group
        self.panel = panel
        self.badge = badge
        self.badgeFrame = badgeFrame
        self.screenBounds = screenBounds
        self.hoveredWindowID = hoveredWindowID
        self.otherCards = otherCards
        renderGallery(animated: true)
    }

    func update(group: MissionControlWindowGroup, badgeFrame: CGRect, screenBounds: CGRect, otherCards: [CGRect]) {
        let old = self.group
        let oldAnchor = anchorFrame
        self.group = group
        let sameWindows = old.windows.count == group.windows.count && zip(old.windows, group.windows).allSatisfy {
            $0.windowID == $1.windowID && $0.title == $1.title
        }
        guard self.badgeFrame != badgeFrame || self.screenBounds != screenBounds || old.name != group.name
            || oldAnchor != anchorFrame || self.otherCards != otherCards || !sameWindows else { return }
        self.badgeFrame = badgeFrame
        self.screenBounds = screenBounds
        self.otherCards = otherCards
        renderGallery(animated: false)
    }

    private var anchorFrame: CGRect {
        (group.windows.first(where: { $0.windowID == hoveredWindowID })?.previewFrame ?? badgeFrame).integral
    }

    func placeGallery(size: CGSize) -> CGRect {
        let anchor = anchorFrame
        let x = min(max(screenBounds.minX + 9, anchor.midX - size.width / 2),
                    screenBounds.maxX - size.width - 9)
        let below = anchor.maxY + 7
        let above = anchor.minY - size.height - 7
        let y = below + size.height <= screenBounds.maxY - 8 ? below : max(screenBounds.minY + 8, above)
        let frame = CGRect(origin: CGPoint(x: x, y: y), size: size).integral
        galleryFrame = frame
        let dimmedArea = otherCards.reduce(CGRect.null) { $0.union($1) }.integral
        panelFrame = frame.union(badgeFrame).union(dimmedArea)
        root.frame = CGRect(origin: .zero, size: panelFrame.size)
        panel.setFrame(Self.cocoaFrame(panelFrame), display: false)
        if panel.contentView !== root {
            panel.contentView = root
        }
        badge.frame = badgeFrame.offsetBy(dx: -panelFrame.minX, dy: -panelFrame.minY)
        if badge.superview !== root {
            root.addSubview(badge)
        }
        updateBackdrop(in: dimmedArea)
        return frame.offsetBy(dx: -panelFrame.minX, dy: -panelFrame.minY)
    }

    private func updateBackdrop(in area: CGRect) {
        backdrop?.removeFromSuperview()
        backdrop = nil
        guard !area.isNull, !area.isEmpty else { return }
        let effect = NSVisualEffectView(frame: area.offsetBy(dx: -panelFrame.minX, dy: -panelFrame.minY))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.alphaValue = 0.79
        let dimmed = otherCards.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) }
        let selected = group.windows.map { $0.previewFrame.offsetBy(dx: -area.minX, dy: -area.minY) }
        effect.maskImage = NSImage(size: area.size, flipped: true) { _ in
            NSColor.white.setFill()
            for rect in dimmed {
                NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
            }
            if let context = NSGraphicsContext.current?.cgContext {
                for rect in selected {
                    context.clear(rect)
                }
            }
            return true
        }
        root.addSubview(effect, positioned: .below, relativeTo: badge)
        backdrop = effect
    }

    func hit(at point: CGPoint) -> MissionControlGroupHit? {
        guard galleryFrame.contains(point) else { return nil }
        return galleryRegions.first { $0.rect.contains(point) }?.hit ?? .background
    }

    func window(at point: CGPoint) -> (id: CGWindowID, frame: CGRect)? {
        guard case let .window(id) = hit(at: point),
              let region = galleryRegions.first(where: { $0.hit == .window(id) }) else { return nil }
        return (id, region.rect)
    }

    func isNearGallery(_ point: CGPoint) -> Bool {
        galleryFrame.insetBy(dx: -5, dy: -9).contains(point)
    }

    func move(to point: CGPoint) {
        let target = galleryRegions.first(where: { $0.rect.contains(point) })?.tile
        guard highlightedTile !== target else { return }
        highlightedTile?.layer?.borderColor = NSColor.white.withAlphaComponent(0.13).cgColor
        target?.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        highlightedTile = target
    }

    @discardableResult
    func page(by delta: Int) -> Bool {
        let next = previewPage + delta
        guard (0 ... pageLimit).contains(next) else { return false }
        previewPage = next
        renderGallery(animated: true)
        return true
    }

    func scroll(at point: CGPoint, delta: Int64) -> Bool {
        guard galleryFrame.contains(point), pageLimit > 0, delta != 0 else { return false }
        let now = CACurrentMediaTime()
        if now - lastScrollTime >= 0.24 {
            lastScrollTime = now
            page(by: delta < 0 ? 1 : -1)
        }
        return true
    }

    func stop(animated: Bool = false) {
        captureTask?.cancel()
        captureTask = nil
        let panel = panel
        let root = root
        let badge = badge
        let badgeFrame = badgeFrame
        let restore = {
            guard panel.contentView === root else { return }
            badge.removeFromSuperview()
            badge.frame = CGRect(origin: .zero, size: badgeFrame.size)
            panel.contentView = badge
            panel.setFrame(Self.cocoaFrame(badgeFrame), display: true)
        }
        if animated, let gallery, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let backdrop = backdrop
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                gallery.animator().alphaValue = 0
                backdrop?.animator().alphaValue = 0
            } completionHandler: { restore() }
        } else {
            restore()
        }
    }

    static func cocoaFrame(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: ScreenGeometry.primaryScreenHeight - rect.maxY,
               width: rect.width, height: rect.height)
    }
}

final class GroupedOverviewCanvas: NSView {
    override var isFlipped: Bool {
        true
    }
}
