import ApplicationServices
import Cocoa

struct MissionControlVisiblePreview {
    let windowID: CGWindowID
    let processID: pid_t
    let frame: CGRect
}

extension MissionControlHoverService {
    func readNativeAppGrouping() {
        usesNativeAppGrouping = CFPreferencesCopyAppValue(
            "expose-group-apps" as CFString, "com.apple.dock" as CFString
        ) as? Bool ?? false
    }

    func overviewPreviewTile(at point: CGPoint, matching ids: Set<CGWindowID>)
        -> (tileElement: AXUIElement, windowID: CGWindowID)? {
        guard let hit = accessibilityService.getMissionControlPreviewTile(at: point, matchingWindowIDs: ids) else {
            return nil
        }
        // AX can hit a tile behind the image WindowManager composited on top.
        guard usesNativeAppGrouping, ids.count > 1 else { return hit }
        let visible = visibleNativePreviews()
        guard let index = visible.firstIndex(where: { $0.windowID == hit.windowID }),
              let front = visible[..<index].first(where: {
                  ids.contains($0.windowID) && $0.frame.insetBy(dx: 3, dy: 3).contains(point)
              }) else { return hit }
        return accessibilityService.getMissionControlPreviewTile(at: point, matchingWindowIDs: [front.windowID]) ?? hit
    }

    private func visibleNativePreviews() -> [MissionControlVisiblePreview] {
        if let visiblePreviewSnapshot { return visiblePreviewSnapshot }
        guard isMissionControlActive,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let screens = NSScreen.screens.map { ScreenGeometry.axBounds(for: $0) }
        // The onscreen query is ordered front-to-back. The all-windows
        // query used for AX eligibility can return a different order.
        let previews: [MissionControlVisiblePreview] = rows.compactMap { row in
            guard let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                  let owner = row[kCGWindowOwnerName as String] as? String,
                  // WindowManager's hover outline is a separate layer-zero
                  // surface larger than the tile, with a transparent center.
                  owner != "WindowManager", owner != "Dock", owner != "Window Server", pid != getpid(),
                  let layer = row[kCGWindowLayer as String] as? Int, (0 ... 3).contains(layer),
                  let bounds = WindowSelectionEngine.boundsRect(for: row),
                  bounds.width >= 32, bounds.height >= 24,
                  screens.contains(where: { screen in
                      bounds.width <= screen.width && bounds.height <= screen.height
                          && screen.contains(CGPoint(x: bounds.midX, y: bounds.midY))
                  }) else { return nil }
            return MissionControlVisiblePreview(windowID: id, processID: pid, frame: bounds)
        }
        visiblePreviewSnapshot = previews
        return previews
    }

    func previewControlCovers(for id: CGWindowID, near frame: CGRect) -> [CGRect] {
        let visible = visibleNativePreviews()
        guard let index = visible.firstIndex(where: { $0.windowID == id }) else {
            return []
        }
        let reach = MissionControlWindowButtonLayout(scale: windowButtonScale).size.width
        let nearby = frame.insetBy(dx: -reach, dy: -reach)
        return visible[..<index].compactMap { $0.frame.intersects(nearby) ? $0.frame : nil }
    }

    func scheduleNativeHoverRaise(for id: CGWindowID, at point: CGPoint) {
        guard usesNativeAppGrouping, searchSession.selectedIndex < 0,
              !isEnabled || !overlay.isRelocated,
              nativeHoverRaiseAnchor.map({ hypot(point.x - $0.x, point.y - $0.y) >= 14 }) ?? true,
              isNativePreviewOccluded(id) else { return }
        nativeHoverRaiseAnchor = point
        let generation = overviewSessionGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.overviewSessionGeneration == generation, self.nativeHoverRaiseAnchor == point else {
                return
            }
            if self.searchSession.selectedIndex < 0, self.nativeHoveredPreview?.label?.windowID == id,
               !self.isEnabled || !self.overlay.isRelocated,
               let cursor = CGEvent(source: nil)?.location, hypot(cursor.x - point.x, cursor.y - point.y) < 14,
               self.raiseNativePreviewIfOccluded(id) {
                return
            }
            self.nativeHoverRaiseAnchor = nil
        }
    }

    /// Raise the owning window without activating the app. WindowManager
    /// updates its own preview stack and continues to handle mouse and gestures.
    @discardableResult
    func raiseNativePreviewIfOccluded(_ id: CGWindowID) -> Bool {
        guard usesNativeAppGrouping, isTracking, isMissionControlActive, !isDragging, !isMouseDown,
              !isSpaceTransitioning, !isOverviewGestureInProgress, !isLabelDismissalPending,
              isMissionControlActiveProvider() else { return false }
        visiblePreviewSnapshot = nil
        guard isNativePreviewOccluded(id),
              spaceService.isWindowOnCurrentSpace(windowID: id),
              let target = accessibilityService.getWindow(forWindowID: id),
              accessibilityService.raiseWindow(target) else { return false }
        visiblePreviewSnapshot = nil
        AppLogger.missionControl.info("Native overview preview raised: window=\(id, privacy: .public)")
        return true
    }

    private func isNativePreviewOccluded(_ id: CGWindowID) -> Bool {
        let visible = visibleNativePreviews()
        guard let index = visible.firstIndex(where: { $0.windowID == id }) else { return false }
        let target = visible[index]
        return visible[..<index].contains { window in
            guard window.processID == target.processID else { return false }
            let overlap = window.frame.intersection(target.frame)
            return overlap.width >= 12 && overlap.height >= 12
        }
    }

    /// WindowServer's bounds are sufficient to detect a possible overlap.
    /// Resolve the actual target through WindowManager AX in that region.
    func canKeepNativeHoveredWindow(_ current: [String: Any], at point: CGPoint) -> Bool {
        guard usesNativeAppGrouping else { return true }
        guard nativeHoveredPreview?.label != nil,
              let pid = current[kCGWindowOwnerPID as String] as? pid_t else { return false }
        let id = current[kCGWindowNumber as String] as? CGWindowID
        return !windows.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowNumber as String] as? CGWindowID != id,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return frame.contains(point)
        }
    }

    func showNativeHoveredWindow(_ info: [String: Any], id: CGWindowID, frame: CGRect) {
        guard usesNativeAppGrouping, isTracking, isMissionControlActive, frame.width >= 40, frame.height >= 32,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let screen = ScreenGeometry.screenContaining(axPoint: CGPoint(x: frame.midX, y: frame.midY))
        else {
            nativeHoveredPreview?.hide()
            return
        }
        let bounds = ScreenGeometry.axBounds(for: screen)
        let clipped = frame.intersection(bounds)
        guard !clipped.isNull, !clipped.isEmpty else {
            nativeHoveredPreview?.hide()
            return
        }
        let existing = nativeHoveredPreview?.label
        let sameTarget = existing?.windowID == id && existing?.processID == pid
        let systemTitle = info[kCGWindowName as String] as? String
        let title = systemTitle.flatMap { $0.isEmpty ? nil : $0 }
            ?? (sameTarget ? existing?.title : accessibilityService.windowTitles(for: pid)[id])
            ?? info[kCGWindowOwnerName as String] as? String ?? ""
        if !sameTarget {
            AppLogger.missionControl.debug("Native hovered preview: window=\(id, privacy: .public)")
        }
        if nativeHoveredPreview == nil {
            nativeHoveredPreview = MissionControlHoveredPreview()
        }
        nativeHoveredPreview?.show(MissionControlWindowLabel(
            windowID: id, processID: pid, title: String(title.prefix(512)), previewFrame: clipped
        ))
    }
}
