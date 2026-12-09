import Cocoa

extension MissionControlGroupsPanel {
    func renderGallery(animated: Bool) {
        captureTask?.cancel()
        images.removeAll()
        galleryRegions.removeAll(keepingCapacity: true)
        gallery?.removeFromSuperview()
        let columns = columnsForOverview()
        pageLimit = (group.windows.count - 1) / columns
        previewPage = min(previewPage, pageLimit)

        let width = min(availableGalleryWidth, CGFloat(columns) * 225 + 29)
        let height: CGFloat = pageLimit > 0 ? 216 : 192
        let enclosure = placeGallery(size: CGSize(width: width, height: height))
        let effect = Self.material(.popover, frame: enclosure, radius: 15)
        effect.blendingMode = .behindWindow
        let content = GroupedOverviewCanvas(frame: effect.bounds)
        effect.addSubview(content)
        root.addSubview(effect, positioned: .below, relativeTo: badge)
        gallery = effect
        addGalleryHeading(to: content, width: width)

        let tileWidth = (width - 24 - CGFloat(columns - 1) * 8) / CGFloat(columns)
        let icon = NSRunningApplication(processIdentifier: group.processID)?.icon
        for (index, window) in group.windows.dropFirst(previewPage * columns).prefix(columns).enumerated() {
            let rect = CGRect(x: 12 + CGFloat(index) * (tileWidth + 8), y: 34, width: tileWidth, height: 146)
            let tile = makeTile(rect: rect, window: window, icon: icon)
            content.addSubview(tile)
            galleryRegions.append(Region(rect: rect.offsetBy(dx: galleryFrame.minX, dy: galleryFrame.minY),
                                         hit: .window(window.windowID), tile: tile))
            if animated {
                Self.animate(tile, offset: 10, duration: 0.28, key: "previewIn", delay: Double(index) * 0.027)
            }
        }
        if pageLimit > 0 {
            addPager(to: content)
        }
        if animated {
            Self.animate(effect, offset: 7, duration: 0.22, key: "stackIn")
        }
        let ids = Set(images.keys)
        captureTask = Task { @MainActor [weak self] in
            await MissionControlGroupThumbnails.load(ids: ids) { id, snapshot in
                guard let self, let view = images[id] else { return }
                view.image = NSImage(cgImage: snapshot, size: NSSize(width: snapshot.width, height: snapshot.height))
                view.isHidden = false
                Self.animate(view, offset: 0, duration: 0.16, key: "imageIn")
            }
        }
    }

    private func columnsForOverview() -> Int {
        min(group.windows.count, max(1, min(4, Int((availableGalleryWidth - 25) / 176))))
    }

    private func addGalleryHeading(to content: NSView, width: CGFloat) {
        let title = Self.text(group.name, size: 14, weight: .semibold,
                              frame: CGRect(x: 13, y: 8, width: max(0, width - 121), height: 20))
        content.addSubview(title)
        let count = Self.text("\(group.windows.count) windows", size: 11, weight: .medium,
                              frame: CGRect(x: width - 106, y: 10, width: 92, height: 18), secondary: true)
        count.alignment = .right
        content.addSubview(count)
    }

    private func addPager(to canvas: NSView) {
        let center = canvas.bounds.midX
        let y: CGFloat = 186
        let label = Self.text("\(previewPage + 1) / \(pageLimit + 1)", size: 11, weight: .medium,
                              frame: CGRect(x: center - 40, y: y + 3, width: 80, height: 18), secondary: true)
        label.alignment = .center
        canvas.addSubview(label)
        for (delta, title) in [(-1, "‹"), (1, "›")] where (0 ... pageLimit).contains(previewPage + delta) {
            let rect = CGRect(x: center + (delta < 0 ? -65 : 38), y: y, width: 27, height: 22)
            canvas.addSubview(Self.pill(title, frame: rect))
            galleryRegions.append(Region(rect: rect.offsetBy(dx: galleryFrame.minX, dy: galleryFrame.minY),
                                         hit: .page(delta)))
        }
    }
}
