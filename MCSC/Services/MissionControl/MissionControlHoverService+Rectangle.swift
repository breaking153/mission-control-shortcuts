import Cocoa

struct RectanglePreviewDrag {
    let windowID: CGWindowID
    let processID: pid_t
    let displayID: CGDirectDisplayID
    let start: CGPoint
    let appURL: URL
}

extension MissionControlHoverService {
    func beginRectangleDrag(on window: [String: Any], id: CGWindowID, at point: CGPoint) {
        guard let processID = window[kCGWindowOwnerPID as String] as? pid_t,
              let displayID = fullscreenDisplayID(at: point),
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.knollsoft.Rectangle") else {
            return
        }
        rectanglePreviewDrag = RectanglePreviewDrag(
            windowID: id, processID: processID, displayID: displayID, start: point, appURL: appURL
        )
    }

    func cancelRectangleDrag() {
        rectanglePreviewDrag = nil
        rectangleSnapGeneration &+= 1
        releaseRectangleSnapPreview()
    }

    func updateRectangleSnapPreview(at point: CGPoint) {
        guard let drag = rectanglePreviewDrag, let (action, screen) = rectangleSnapTarget(for: drag, at: point) else {
            rectangleSnapPreview?.hide()
            return
        }
        if rectangleSnapPreview == nil {
            rectangleSnapPreview = MissionControlSnapPreview()
        }
        rectangleSnapPreview?.show(in: action.frame(in: screen.visibleFrame))
    }

    func releaseRectangleSnapPreview() {
        rectangleSnapPreview?.stop()
        rectangleSnapPreview = nil
    }

    private func rectangleSnapTarget(for drag: RectanglePreviewDrag, at point: CGPoint)
        -> (MissionControlSnapTarget, NSScreen)? {
        guard isMissionControlActive, !isSpaceTransitioning, !isLabelDismissalPending,
              !isOverviewGestureInProgress,
              hypot(point.x - drag.start.x, point.y - drag.start.y) >= 12,
              let screen = ScreenGeometry.screenContaining(axPoint: point),
              (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                == drag.displayID,
              !missionControlSpacesBarFrames.contains(where: { $0.contains(point) }),
              let action = MissionControlSnapTarget.at(point, in: ScreenGeometry.axBounds(for: screen)) else {
            return nil
        }
        return (action, screen)
    }

    func requestRectangleSnap(for drag: RectanglePreviewDrag, at point: CGPoint) -> Bool {
        guard let (target, _) = rectangleSnapTarget(for: drag, at: point),
              !isMissionControlSpaceControl(at: point),
              let spaceID = spaceService.activeDisplaySpaces()[drag.displayID],
              spaceService.spaceIDs(for: drag.windowID).contains(spaceID)
        else { return false }

        let action = target.rawValue
        AppLogger.missionControl.info("Rectangle edge drop: window=\(drag.windowID, privacy: .public) action=\(action, privacy: .public)")
        prepareForOverviewDismissal()
        let request = rectangleSnapGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
            guard let self, self.rectangleSnapGeneration == request,
                  self.spaceService.activeDisplaySpaces()[drag.displayID] == spaceID else { return }
            // Let WindowManager receive the real mouse-up before sending Escape.
            if self.missionControlService?.checkMissionControlActive(force: true)
                ?? self.isMissionControlActiveProvider() {
                self.postOverviewEscape()
            }
            self.finishRectangleSnap(for: drag, spaceID: spaceID, action: action,
                                     request: request, focusRequested: false, remainingAttempts: 32)
        }
        return true
    }

    private func finishRectangleSnap(for drag: RectanglePreviewDrag, spaceID: Int, action: String,
                                     request: UInt, focusRequested: Bool, remainingAttempts: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, self.isTracking, self.isSessionEnabled, self.rectangleSnapGeneration == request,
                  self.spaceService.activeDisplaySpaces()[drag.displayID] == spaceID else { return }

            let overviewActive = self.missionControlService?.checkMissionControlActive(force: true)
                ?? self.isMissionControlActiveProvider()
            guard self.rectangleSnapGeneration == request else { return }

            var attemptedFocus = focusRequested
            if !overviewActive,
               self.spaceService.spaceIDs(for: drag.windowID).contains(spaceID),
               let window = self.accessibilityService.getWindow(forWindowID: drag.windowID),
               let app = self.accessibilityService.getAppFromElement(window), app.processIdentifier == drag.processID {
                if self.accessibilityService.isFrontmostWindow(window),
                   let url = URL(string: "rectangle://execute-action?name=\(action)") {
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.activates = false
                    NSWorkspace.shared.open([url], withApplicationAt: drag.appURL, configuration: configuration) { _, error in
                        if let error {
                            AppLogger.missionControl.error("Rectangle action failed: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                    AppLogger.missionControl.info("Rectangle snap requested: window=\(drag.windowID, privacy: .public) action=\(action, privacy: .public)")
                    return
                }
                if !attemptedFocus {
                    attemptedFocus = true
                    self.accessibilityService.activate(app: app, window: window)
                }
            }

            guard remainingAttempts > 1 else {
                AppLogger.missionControl.warning("Rectangle snap timed out: window=\(drag.windowID, privacy: .public)")
                if overviewActive, self.isLabelDismissalPending {
                    self.isLabelDismissalPending = false
                    self.beginSpaceTransition()
                }
                return
            }
            self.finishRectangleSnap(for: drag, spaceID: spaceID, action: action, request: request,
                                     focusRequested: attemptedFocus, remainingAttempts: remainingAttempts - 1)
        }
    }
}
