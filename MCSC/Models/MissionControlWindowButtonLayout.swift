import CoreGraphics

enum MissionControlWindowButton: Int, CaseIterable {
    case close, minimize, fullscreen
}

/// Visible symbols sit inside larger, adjacent hit cells with no dead gaps.
struct MissionControlWindowButtonLayout {
    let scale: CGFloat
    let isVertical: Bool

    init(scale: CGFloat, isVertical: Bool = false) {
        self.scale = scale.isFinite ? min(max(scale, 0.75), 2) : 1.25
        self.isVertical = isVertical
    }

    var hitSide: CGFloat {
        40 * scale
    }

    var size: CGSize {
        isVertical ? CGSize(width: hitSide, height: hitSide * 3) : CGSize(width: hitSide * 3, height: hitSide)
    }

    func hitFrame(for button: MissionControlWindowButton) -> CGRect {
        let offset = CGFloat(button.rawValue) * hitSide
        return CGRect(x: isVertical ? 0 : offset, y: isVertical ? offset : 0, width: hitSide, height: hitSide)
    }

    func visualFrame(for button: MissionControlWindowButton) -> CGRect {
        hitFrame(for: button).insetBy(dx: 4 * scale, dy: 4 * scale)
    }

    func button(at point: CGPoint) -> MissionControlWindowButton? {
        MissionControlWindowButton.allCases.first { hitFrame(for: $0).contains(point) }
    }

    func panelFrame(anchor: CGPoint, screen: CGRect) -> CGRect {
        CGRect(
            x: min(max(anchor.x - hitSide / 2, screen.minX + 2), screen.maxX - size.width - 2),
            y: min(max(anchor.y - hitSide / 2, screen.minY + 2), screen.maxY - size.height - 2),
            width: size.width, height: size.height
        )
    }

    static func placement(scale: CGFloat, anchor: CGPoint, preview: CGRect, screen: CGRect, avoiding covers: [CGRect])
        -> (layout: Self, frame: CGRect)? {
        let horizontal = Self(scale: scale)
        let preferred = horizontal.panelFrame(anchor: anchor, screen: screen)
        let obstacles = covers.map { $0.insetBy(dx: -2, dy: -2) }
        if !obstacles.contains(where: { $0.intersects(preferred) }) {
            return (horizontal, preferred)
        }

        let safeScreen = screen.insetBy(dx: 2, dy: 2)
        let tile = preview.intersection(safeScreen)
        guard !tile.isEmpty, !tile.isNull else { return nil }
        let vertical = Self(scale: scale, isVertical: true)
        for layout in [horizontal, vertical] {
            if let frame = layout.uncoveredFrame(near: preferred.origin, in: tile, avoiding: obstacles) {
                return (layout, frame)
            }
        }

        // A narrow exposed edge may only fit part of the hit area. Keep the
        // panel attached to the tile and place the remaining area just outside.
        for layout in [horizontal, vertical] {
            if let frame = layout.uncoveredFrame(near: preferred.origin, in: safeScreen, touching: tile,
                                                 avoiding: obstacles) {
                return (layout, frame)
            }
        }
        return nil
    }

    private func uncoveredFrame(near anchor: CGPoint, in bounds: CGRect, touching tile: CGRect? = nil,
                                avoiding obstacles: [CGRect]) -> CGRect? {
        let size = size
        let contact: CGFloat = 4
        let minX = max(bounds.minX, tile.map { $0.minX + contact - size.width } ?? bounds.minX)
        let maxX = min(bounds.maxX - size.width, tile.map { $0.maxX - contact } ?? bounds.maxX)
        let minY = max(bounds.minY, tile.map { $0.minY + contact - size.height } ?? bounds.minY)
        let maxY = min(bounds.maxY - size.height, tile.map { $0.maxY - contact } ?? bounds.maxY)
        guard minX <= maxX, minY <= maxY else { return nil }

        let region = CGRect(x: minX, y: minY, width: maxX - minX + size.width, height: maxY - minY + size.height)
        let blockers = obstacles.filter { $0.intersects(region) }
        let preferredX = min(max(anchor.x, minX), maxX)
        let preferredY = min(max(anchor.y, minY), maxY)
        // The nearest legal origin is the preferred origin or lies against
        // an obstacle or region edge. Examine only those coordinates.
        var rows: Set<CGFloat> = [preferredY, minY, maxY]
        for blocker in blockers {
            let top = blocker.minY - size.height
            if (minY ... maxY).contains(top) { rows.insert(top) }
            if (minY ... maxY).contains(blocker.maxY) { rows.insert(blocker.maxY) }
        }

        var closest: CGRect?
        var closestDistance = CGFloat.infinity
        for y in rows.sorted() {
            let dy = y - preferredY
            guard dy * dy < closestDistance else { continue }
            let nearby = blockers.filter { $0.minY < y + size.height && $0.maxY > y }
            var columns: Set<CGFloat> = [preferredX, minX, maxX]
            for blocker in nearby {
                let left = blocker.minX - size.width
                if (minX ... maxX).contains(left) { columns.insert(left) }
                if (minX ... maxX).contains(blocker.maxX) { columns.insert(blocker.maxX) }
            }

            for x in columns.sorted() {
                let dx = x - preferredX
                let distance = dx * dx + dy * dy
                guard distance < closestDistance,
                      !nearby.contains(where: { $0.minX < x + size.width && $0.maxX > x }) else { continue }
                closest = CGRect(origin: CGPoint(x: x, y: y), size: size)
                closestDistance = distance
            }
        }
        return closest
    }
}
