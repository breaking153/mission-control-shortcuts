/// Stores zero-based mouse button numbers. Button 2 is the middle button.
struct DesktopMouseBindings: Equatable {
    enum Direction: CaseIterable {
        case left, right
    }

    static let supportedButtons = 2 ... 31
    static let defaults = Self(left: 3, right: 4)

    private var left: Int?
    private var right: Int?

    private init(left: Int?, right: Int?) {
        self.left = left
        self.right = right
    }

    init(stored: [Int]?) {
        guard let stored, stored.count == 2 else {
            self = Self.defaults
            return
        }
        self.init(left: nil, right: nil)
        assign(stored[0], to: .left)
        assign(stored[1], to: .right)
    }

    var stored: [Int] {
        [left ?? 0, right ?? 0]
    }

    subscript(direction: Direction) -> Int? {
        direction == .left ? left : right
    }

    func direction(for button: Int) -> Direction? {
        if left == button {
            return .left
        }
        if right == button {
            return .right
        }
        return nil
    }

    mutating func assign(_ button: Int?, to direction: Direction) {
        let button = button.flatMap { Self.supportedButtons.contains($0) ? $0 : nil }
        switch direction {
        case .left:
            left = button
            if right == button {
                right = nil
            }
        case .right:
            right = button
            if left == button {
                left = nil
            }
        }
    }
}
