import Cocoa

/// Shows a title and outline in the native tile's bounds. Pointer events go
/// straight to the existing Mission Control controls and native thumbnails.
@MainActor
final class MissionControlHoveredPreview {
    private let panel: NSPanel
    private let view = PreviewView()
    private(set) var label: MissionControlWindowLabel?

    init() {
        let level = NSWindow.Level(Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        panel = OverlayPanelFactory.createPanel(contentRect: .zero, level: level, ignoresMouseEvents: true)
        panel.animationBehavior = .none
        panel.contentView = view
        view.autoresizingMask = [.width, .height]
    }

    func show(_ next: MissionControlWindowLabel) {
        guard label != next || !panel.isVisible else { return }
        label = next
        view.title = next.title
        let frame = next.previewFrame
        let origin = ScreenGeometry.cocoaPoint(for: CGPoint(x: frame.minX, y: frame.maxY))
        panel.setFrame(CGRect(origin: origin, size: frame.size), display: true, animate: false)
        view.needsDisplay = true
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        guard label != nil else { return }
        label = nil
        view.title = ""
        panel.orderOut(nil)
    }

    func stop() {
        hide()
        panel.close()
    }
}

@MainActor
private final class PreviewView: NSView {
    var title = ""

    override func draw(_: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.white.withAlphaComponent(0.52).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        guard !title.isEmpty else { return }

        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.white, .paragraphStyle: paragraph
        ]
        let text = title as NSString
        let width = min(bounds.width - 8, ceil(text.size(withAttributes: attributes).width) + 18)
        guard width > 18 else { return }
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let maxTextHeight = min(32, bounds.height - 16)
        let textBounds = text.boundingRect(with: CGSize(width: width - 18, height: maxTextHeight),
                                           options: options, attributes: attributes)
        let height = min(maxTextHeight, ceil(textBounds.height)) + 8
        let pill = CGRect(x: bounds.midX - width / 2, y: 5, width: width, height: height)
        NSColor(white: 0.08, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 7, yRadius: 7).fill()
        text.draw(with: pill.insetBy(dx: 9, dy: 4), options: options, attributes: attributes)
    }
}
