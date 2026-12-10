import CoreGraphics

enum MissionControlSnapTarget: String {
    case leftHalf = "left-half"
    case rightHalf = "right-half"
    case bottomHalf = "bottom-half"
    case firstThird = "first-third"
    case centerThird = "center-third"
    case lastThird = "last-third"

    static func at(_ point: CGPoint, in bounds: CGRect) -> Self? {
        let edge: CGFloat = 16
        let topClearance: CGFloat = 72
        guard bounds.contains(point), point.y >= bounds.minY + topClearance else { return nil }

        if point.y >= bounds.maxY - edge {
            if bounds.height > bounds.width { return .bottomHalf }
            let horizontalFraction = (point.x - bounds.minX) / bounds.width
            if horizontalFraction < 1.0 / 3 { return .firstThird }
            if horizontalFraction >= 2.0 / 3 { return .lastThird }
            return .centerThird
        }
        if point.x < bounds.minX + edge { return .leftHalf }
        if point.x >= bounds.maxX - edge { return .rightHalf }
        return nil
    }

    func frame(in visibleFrame: CGRect) -> CGRect {
        var destination = visibleFrame
        switch self {
        case .bottomHalf:
            destination.size.height /= 2
        case .leftHalf, .rightHalf:
            destination.size.width /= 2
            if self == .rightHalf {
                destination.origin.x += destination.width
            }
        case .firstThird, .centerThird, .lastThird:
            destination.size.width /= 3
            if self == .centerThird {
                destination.origin.x += destination.width
            } else if self == .lastThird {
                destination.origin.x += 2 * destination.width
            }
        }
        return destination
    }
}
