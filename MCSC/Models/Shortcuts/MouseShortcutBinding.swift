struct MouseShortcutBinding: Equatable {
    enum Modifiers: Int {
        case shift = 1, command, commandShift

        var displayString: String {
            switch self {
            case .shift: "⇧"
            case .command: "⌘"
            case .commandShift: "⇧ ⌘"
            }
        }
    }

    let button: Int
    let modifiers: Modifiers

    var displayString: String {
        "\(modifiers.displayString) Mouse \(button + 1)"
    }
}
