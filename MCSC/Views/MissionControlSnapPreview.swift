import Cocoa

@MainActor
final class MissionControlSnapPreview: FloatingOverlayProtocol {
    private let panel: NSPanel

    init() {
        // Above the overview canvas and below MCSC's action buttons.
        let level = NSWindow.Level(Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        panel = OverlayPanelFactory.createPanel(contentRect: .zero, level: level, ignoresMouseEvents: true)
        panel.animationBehavior = .none
        panel.contentView = SnapFrameView()
    }

    var isVisible: Bool { panel.isVisible }

    func show(in frame: CGRect) {
        if panel.frame != frame {
            panel.setFrame(frame, display: true, animate: false)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func stop() {
        panel.close()
    }
}

@MainActor
private final class SnapFrameView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12)
        let accent = NSColor.controlAccentColor
        accent.withAlphaComponent(0.15).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.72).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}
