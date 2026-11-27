/// Stores the complete mouse chord for each direction.
struct DesktopMouseBindings: Equatable {
    enum Direction: CaseIterable {
        case left, right
    }

    static let supportedButtons = 2 ... 31
    static let defaults = Self(
        left: MouseShortcutBinding(button: 3, modifiers: .shift),
        right: MouseShortcutBinding(button: 4, modifiers: .shift)
    )

    private var left: MouseShortcutBinding?
    private var right: MouseShortcutBinding?

    private init(left: MouseShortcutBinding?, right: MouseShortcutBinding?) {
        self.left = left
        self.right = right
    }

    init(stored: [Int]?) {
        guard let stored else {
            self = Self.defaults
            return
        }
        switch stored.count {
        case 2:
            // Earlier builds stored only the mouse button and always used Shift.
            self.init(left: Self.decode(stored[0], modifiers: MouseShortcutBinding.Modifiers.shift.rawValue),
                      right: Self.decode(stored[1], modifiers: MouseShortcutBinding.Modifiers.shift.rawValue))
        case 4:
            self.init(left: Self.decode(stored[0], modifiers: stored[1]),
                      right: Self.decode(stored[2], modifiers: stored[3]))
        default:
            self = Self.defaults
        }
        if let right, left == right {
            left = nil
        }
    }

    var stored: [Int] {
        [left?.button ?? 0, left?.modifiers.rawValue ?? 0, right?.button ?? 0, right?.modifiers.rawValue ?? 0]
    }

    subscript(direction: Direction) -> MouseShortcutBinding? {
        direction == .left ? left : right
    }

    func direction(for binding: MouseShortcutBinding) -> Direction? {
        if left == binding {
            return .left
        }
        if right == binding {
            return .right
        }
        return nil
    }

    mutating func assign(_ binding: MouseShortcutBinding?, to direction: Direction) {
        let binding = binding.flatMap { Self.supportedButtons.contains($0.button) ? $0 : nil }
        switch direction {
        case .left:
            left = binding
            if let binding, right == binding {
                right = nil
            }
        case .right:
            right = binding
            if let binding, left == binding {
                left = nil
            }
        }
    }

    private static func decode(_ button: Int, modifiers: Int) -> MouseShortcutBinding? {
        guard supportedButtons.contains(button), let modifiers = MouseShortcutBinding.Modifiers(rawValue: modifiers)
        else { return nil }
        return MouseShortcutBinding(button: button, modifiers: modifiers)
    }
}
