import CoreGraphics
import ScreenCaptureKit

/// Single frames, limited to the currently displayed tiles. Never creates a
/// stream or requests capture access while the overview is open.
@MainActor
enum MissionControlGroupThumbnails {
    static func load(ids: Set<CGWindowID>, receive: (CGWindowID, CGImage) -> Void) async {
        guard !ids.isEmpty, CGPreflightScreenCaptureAccess(), !Task.isCancelled,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        else { return }
        for window in content.windows where ids.contains(window.windowID) {
            guard !Task.isCancelled else { return }
            let config = SCStreamConfiguration()
            let width = window.frame.width
            let height = window.frame.height
            guard width > 0, height > 0 else { continue }
            let scale = min(1, 440 / max(width, height))
            config.width = max(2, Int(width * scale))
            config.height = max(2, Int(height * scale))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
               !Task.isCancelled {
                receive(window.windowID, image)
            }
        }
    }
}
