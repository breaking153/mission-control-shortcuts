import Cocoa

extension MissionControlGroupsPanel {
    func makeTile(rect: CGRect, window: MissionControlWindowLabel, icon: NSImage?) -> NSView {
        let tile = GroupedOverviewCanvas(frame: rect)
        Self.surface(tile, radius: 12, color: NSColor.white.withAlphaComponent(0.065))
        let art = CGRect(x: 8, y: 7, width: rect.width - 16, height: rect.height - 31)
        let windowArt = GroupedOverviewCanvas(frame: art)
        Self.surface(windowArt, radius: 7, color: NSColor(white: 0.10, alpha: 0.92))
        windowArt.layer?.masksToBounds = true
        tile.addSubview(windowArt)
        let fallback = NSImageView(frame: CGRect(x: art.width / 2 - 17, y: art.height / 2 - 17, width: 34, height: 34))
        fallback.image = icon ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        fallback.imageScaling = .scaleProportionallyUpOrDown
        windowArt.addSubview(fallback)
        let preview = NSImageView(frame: windowArt.bounds)
        preview.imageScaling = .scaleProportionallyUpOrDown
        Self.surface(preview, radius: 0, color: NSColor(white: 0.09, alpha: 1))
        preview.isHidden = true
        windowArt.addSubview(preview)
        images[window.windowID] = preview

        let title = Self.text(window.title, size: 11, weight: .medium,
                              frame: CGRect(x: 8, y: rect.height - 21, width: rect.width - 16, height: 17))
        title.alignment = .center
        tile.addSubview(title)
        tile.setAccessibilityLabel(window.title)
        return tile
    }

    static func material(_ material: NSVisualEffectView.Material, frame: CGRect,
                         radius: CGFloat) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: frame)
        view.material = material
        view.state = .active
        surface(view, radius: radius, color: NSColor(white: 0.08, alpha: 0.58))
        view.layer?.masksToBounds = true
        return view
    }

    static func text(_ value: String, size: CGFloat, weight: NSFont.Weight, frame: CGRect,
                     secondary: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.frame = frame
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1
        return field
    }

    static func pill(_ title: String, frame: CGRect) -> NSView {
        let view = GroupedOverviewCanvas(frame: frame)
        surface(view, radius: frame.height / 2, color: NSColor.white.withAlphaComponent(0.10))
        let field = text(title, size: 11, weight: .medium,
                         frame: CGRect(x: 3, y: (frame.height - 16) / 2, width: frame.width - 6, height: 16))
        field.alignment = .center
        view.addSubview(field)
        return view
    }

    private static func surface(_ view: NSView, radius: CGFloat, color: NSColor) {
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.borderWidth = radius > 0 ? 1 : 0
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.13).cgColor
        view.layer?.backgroundColor = color.cgColor
    }

    static func animate(_ view: NSView, offset: CGFloat, duration: CFTimeInterval, key: String,
                        delay: CFTimeInterval = 0) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = min(duration, 0.18)
        let rise = CAKeyframeAnimation(keyPath: "transform.translation.y")
        rise.values = [offset, -offset * 0.12, 0]
        rise.keyTimes = [0, 0.78, 1]
        rise.duration = duration
        let batch = CAAnimationGroup()
        batch.animations = [fade, rise]
        batch.duration = duration
        batch.timingFunction = CAMediaTimingFunction(name: .easeOut)
        batch.beginTime = CACurrentMediaTime() + delay
        batch.fillMode = .backwards
        view.layer?.add(batch, forKey: key)
    }
}
