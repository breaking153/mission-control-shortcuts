import CoreGraphics

/// The lead window is the native preview carrying this group's badge.
struct MissionControlWindowGroup: Equatable {
    let anchorID: CGWindowID
    let processID: Int32
    let name: String
    let windows: [MissionControlWindowLabel]
}

enum MissionControlGroupHit: Equatable {
    case badge(CGWindowID)
    case window(CGWindowID)
    case page(Int)
    case background
}

struct MissionControlGroupPress {
    let hit: MissionControlGroupHit
    let point: CGPoint
}
