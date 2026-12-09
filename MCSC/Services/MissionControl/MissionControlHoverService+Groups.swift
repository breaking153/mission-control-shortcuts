import Cocoa

extension MissionControlHoverService {
    /// Group only windows whose native previews share an active display/Space.
    /// Leave WindowManager responsible for the placement of every preview.
    func refreshOverviewGroups(_ labels: [MissionControlWindowLabel]) -> Set<CGWindowID> {
        guard isGroupingEnabled else { return [] }
        let order = Dictionary(windows.enumerated().compactMap { index, info -> (CGWindowID, Int)? in
            (info[kCGWindowNumber as String] as? CGWindowID).map { ($0, index) }
        }, uniquingKeysWith: min)
        var next: [CGWindowID: MissionControlWindowGroup] = [:]
        for screen in NSScreen.screens {
            let bounds = ScreenGeometry.axBounds(for: screen)
            let visible = labels.filter { bounds.contains(CGPoint(x: $0.previewFrame.midX, y: $0.previewFrame.midY)) }
            for (pid, previews) in Dictionary(grouping: visible, by: \.processID) where previews.count > 1 {
                let ranked = previews.sorted { lhs, rhs in
                    let a = order[lhs.windowID] ?? .max
                    let b = order[rhs.windowID] ?? .max
                    return a == b ? lhs.windowID < rhs.windowID : a < b
                }
                // Keep a stable anchor during the session if it still exists.
                let old = ranked.first { overviewGroups[$0.windowID]?.processID == pid }
                guard let lead = old ?? ranked.first else { continue }
                let name = overviewGroups[lead.windowID]?.name ?? NSRunningApplication(processIdentifier: pid)?
                    .localizedName
                    ?? lead.title
                let ordered = ranked.sorted {
                    let titleOrder = $0.title.localizedStandardCompare($1.title)
                    return titleOrder == .orderedSame ? $0.windowID < $1.windowID : titleOrder == .orderedAscending
                }
                next[lead.windowID] = MissionControlWindowGroup(anchorID: lead.windowID, processID: pid, name: name,
                                                                windows: ordered)
            }
        }
        if let active = groupGallery?.group.anchorID, next[active] == nil {
            collapseGroupGallery()
        }
        let countChanged = overviewGroups.count != next.count
        overviewGroups = next
        guard !next.isEmpty else {
            releaseOverviewGroups()
            return []
        }
        groupedPreviewFrames = labels.sorted { (order[$0.windowID] ?? .max) < (order[$1.windowID] ?? .max) }
        groupAnchorsByWindow = Dictionary(next.values.flatMap { group in
            group.windows.map { ($0.windowID, group.anchorID) }
        }, uniquingKeysWith: { first, _ in first })
        let badges = next.values.compactMap { group -> MissionControlWindowLabel? in
            guard let lead = group.windows.first(where: { $0.windowID == group.anchorID }) else { return nil }
            return MissionControlWindowLabel(windowID: lead.windowID, processID: lead.processID,
                                             title: "\(group.name) · \(group.windows.count)",
                                             previewFrame: lead.previewFrame)
        }
        if groupBadgeOverlay == nil {
            groupBadgeOverlay = MissionControlLabelsOverlay(staysVisibleOnHover: true)
        }
        groupBadgeOverlay?.show(badges, style: MissionControlLabelStyle(
            position: .bottom, iconPosition: .leading, iconSize: 19, fontSize: 12
        ))
        if let active = groupGallery, let group = next[active.group.anchorID],
           let badge = groupBadgeOverlay?.badge(for: group.anchorID), let bounds = galleryBounds(around: badge.frame) {
            active.update(group: group, badgeFrame: badge.frame, screenBounds: bounds,
                          otherCards: dimmedCards(for: group, in: bounds))
        }
        if let point = CGEvent(source: nil)?.location {
            updateGroupHover(at: point)
        }
        if countChanged {
            AppLogger.missionControl.info("Native preview groups displayed: \(next.count, privacy: .public)")
        }
        return Set(next.values.flatMap { $0.windows.map(\.windowID) })
    }

    private func galleryBounds(around badge: CGRect) -> CGRect? {
        let point = CGPoint(x: badge.midX, y: badge.midY)
        guard let screen = ScreenGeometry.screenContaining(axPoint: point) else { return nil }
        let bounds = ScreenGeometry.axBounds(for: screen)
        let barBottom = missionControlSpacesBarFrames.lazy.filter { $0.intersects(bounds) }.map(\.maxY).max()
        let top = max(bounds.minY + 106, (barBottom ?? bounds.minY) + 6)
        return CGRect(x: bounds.minX, y: top, width: bounds.width, height: max(1, bounds.maxY - top - 44))
    }

    func updateGroupHover(at point: CGPoint) {
        guard groupBadgeOverlay != nil, !consumesCloseButtonMouseUp, !consumesGroupMouseUp else { return }
        groupGallery?.move(to: point)
        let target = groupGallery?.isNearGallery(point) == true ? groupGallery?.group.anchorID : groupAnchor(at: point)
        if target == groupHoverTarget, groupHoverTimer != nil {
            return
        }
        groupHoverTimer?.invalidate()
        groupHoverTimer = nil
        groupHoverTarget = target
        guard target != groupGallery?.group.anchorID else { return }
        groupHoverTimer = Timer.scheduledCommon(
            interval: target == nil ? 0.20 : 0.18,
            repeats: false,
            tolerance: 0.012
        ) {
            [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.groupHoverTarget == target else { return }
                self.groupHoverTimer = nil
                if let target {
                    let point = CGEvent(source: nil)?.location
                    self.showGroupGallery(for: target, at: point)
                } else {
                    self.collapseGroupGallery(animated: true)
                }
            }
        }
    }

    func collapseGroupGallery(animated: Bool = false) {
        groupHoverTimer?.invalidate()
        groupHoverTimer = nil
        groupHoverTarget = nil
        groupGallery?.stop(animated: animated)
        groupGallery = nil
    }

    func releaseOverviewGroups() {
        groupPress = nil
        collapseGroupGallery()
        groupBadgeOverlay?.invalidate()
        groupBadgeOverlay = nil
        overviewGroups.removeAll(keepingCapacity: false)
        groupedPreviewFrames.removeAll(keepingCapacity: false)
        groupAnchorsByWindow.removeAll(keepingCapacity: false)
    }

    private func groupAnchor(at point: CGPoint) -> CGWindowID? {
        if let badge = groupBadgeOverlay?.badgeID(at: point) {
            return badge
        }
        guard overlayRect?.contains(point) != true,
              let card = groupedPreviewFrames.first(where: { $0.previewFrame.contains(point) }) else { return nil }
        return groupAnchorsByWindow[card.windowID]
    }

    private func dimmedCards(for group: MissionControlWindowGroup, in bounds: CGRect) -> [CGRect] {
        groupedPreviewFrames.compactMap { window in
            guard groupAnchorsByWindow[window.windowID] != group.anchorID else { return nil }
            let visible = window.previewFrame.intersection(bounds)
            return visible.isNull || visible.isEmpty ? nil : visible.integral
        }
    }

    private func showGroupGallery(for id: CGWindowID, at point: CGPoint?) {
        guard isMissionControlActive, !isLabelDismissalPending, !isSpaceTransitioning,
              !isMouseDown, !isDragging, !isOverviewGestureInProgress,
              let group = overviewGroups[id], let badge = groupBadgeOverlay?.badge(for: id),
              let bounds = galleryBounds(around: badge.frame), bounds.width >= 210, bounds.height >= 185,
              groupGallery?.group.anchorID != id else { return }
        if let point, groupAnchor(at: point) != id {
            return
        }
        let hovered = point.flatMap { point in group.windows.first { $0.previewFrame.contains(point) } }
        collapseGroupGallery()
        groupGallery = MissionControlGroupsPanel(group: group, panel: badge.panel, badge: badge.view,
                                                 badgeFrame: badge.frame, screenBounds: bounds,
                                                 hoveredWindowID: hovered?.windowID, otherCards: dimmedCards(
                                                     for: group,
                                                     in: bounds
                                                 ))
        AppLogger.missionControl.info("Native group expanded: \(group.windows.count, privacy: .public) windows")
    }

    func groupHit(at point: CGPoint) -> MissionControlGroupHit? {
        if let hit = groupGallery?.hit(at: point) {
            return hit
        }
        return groupBadgeOverlay?.badgeID(at: point).map(MissionControlGroupHit.badge)
    }

    func groupWindow(at point: CGPoint) -> (info: [String: Any], id: CGWindowID, frame: CGRect)? {
        guard let tile = groupGallery?.window(at: point),
              let info = windows.first(where: { $0[kCGWindowNumber as String] as? CGWindowID == tile.id }) else {
            return nil
        }
        return (info, tile.id, tile.frame)
    }

    func showGroupedWindowControls(for frame: CGRect) {
        let fittedScale = min(windowButtonScale, max(0.75, (frame.width - 8) / 120))
        overlay.buttonScale = fittedScale
        let layout = MissionControlWindowButtonLayout(scale: fittedScale)
        let button = CGRect(x: frame.midX - layout.size.width / 2, y: frame.minY + 3,
                            width: layout.hitSide, height: layout.hitSide)
        overlay.show(for: frame, closeButtonFrame: button, mode: currentOverlayMode)
    }

    func beginGroupPress(at point: CGPoint) -> Bool {
        guard let hit = groupHit(at: point) else {
            collapseGroupGallery()
            return false
        }
        groupPress = MissionControlGroupPress(hit: hit, point: point)
        consumesGroupMouseUp = true
        return true
    }

    func dragGroupPress(to point: CGPoint) -> Bool {
        guard consumesGroupMouseUp else { return false }
        if let start = groupPress?.point, hypot(point.x - start.x, point.y - start.y) > 7 {
            groupPress = nil
        }
        return true
    }

    func finishGroupPress(at point: CGPoint) -> Bool {
        guard consumesGroupMouseUp else { return false }
        consumesGroupMouseUp = false
        defer { groupPress = nil }
        guard let press = groupPress, isMissionControlActive, !isSpaceTransitioning,
              groupHit(at: point) == press.hit else { return true }
        switch press.hit {
        case let .badge(id): showGroupGallery(for: id, at: point)
        case let .page(delta): groupGallery?.page(by: delta)
        case .background: break
        case let .window(id):
            guard let label = groupGallery?.group.windows.first(where: { $0.windowID == id }) else { return true }
            let generation = overviewSessionGeneration
            DispatchQueue.main.async { [weak self] in self?.selectGroupedWindow(label, generation: generation) }
        }
        return true
    }

    private func selectGroupedWindow(_ label: MissionControlWindowLabel, generation: UInt) {
        guard overviewSessionGeneration == generation, !isSpaceTransitioning, !isLabelDismissalPending,
              missionControlService?.checkMissionControlActive(force: true) ?? isMissionControlActiveProvider(),
              overviewSessionGeneration == generation, spaceService.isWindowOnCurrentSpace(windowID: label.windowID),
              windows.contains(where: { $0[kCGWindowNumber as String] as? CGWindowID == label.windowID
                      && $0[kCGWindowOwnerPID as String] as? pid_t == label.processID
              }) else { return }
        let center = CGPoint(x: label.previewFrame.midX, y: label.previewFrame.midY)
        guard let (element, id) = accessibilityService.getMissionControlPreviewTile(
            at: center, matchingWindowIDs: [label.windowID]
        ), id == label.windowID else { return }
        let expectedIDs = Set(windows.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        prepareForOverviewDismissal()
        if !accessibilityService.performAction("AXPress", on: element),
           accessibilityService.getMissionControlPreviewTile(at: center, matchingWindowIDs: expectedIDs)?
               .windowID == id {
            WindowActivationAction.performSyntheticClick(at: center)
        }
        AppLogger.missionControl.info("Grouped preview selected: window=\(id, privacy: .public)")
    }
}
