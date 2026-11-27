import Foundation

extension ShortcutConfiguration {
    private static let windowMouseStorageKey = "mcsc.shortcuts.windowMouseButtons"

    func isDesktopMouseBinding(_ binding: MouseShortcutBinding) -> Bool {
        desktopMouseBindings.direction(for: binding) != nil
    }

    mutating func setDesktopMouseBinding(
        _ binding: MouseShortcutBinding?,
        for direction: DesktopMouseBindings.Direction
    ) {
        desktopMouseBindings.assign(binding, to: direction)
        windowMouseBindings = windowMouseBindings.filter { !isDesktopMouseBinding($0.value) }
    }

    @discardableResult
    mutating func setWindowMouseBinding(_ binding: MouseShortcutBinding?, for action: RoutedAction) -> Bool {
        if let binding {
            guard !isDesktopMouseBinding(binding) else { return false }
            setBinding(nil, for: action)
            windowMouseBindings = windowMouseBindings.filter { $0.value != binding }
        }
        windowMouseBindings[action] = binding
        return true
    }

    func persistWindowMouseBindings() {
        let values = windowMouseBindings.map { ($0.key.rawValue, [$0.value.button, $0.value.modifiers.rawValue]) }
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: values), forKey: Self.windowMouseStorageKey)
    }

    mutating func loadWindowMouseBindings() {
        guard let rows = UserDefaults.standard.dictionary(forKey: Self.windowMouseStorageKey) as? [String: [Int]] else {
            return
        }
        for action in [RoutedAction.close, .minimize, .fullscreen, .moveNextDesktop, .movePreviousDesktop] {
            guard let row = rows[action.rawValue], row.count == 2,
                  DesktopMouseBindings.supportedButtons.contains(row[0]),
                  let modifiers = MouseShortcutBinding.Modifiers(rawValue: row[1]) else { continue }
            let binding = MouseShortcutBinding(button: row[0], modifiers: modifiers)
            if !isDesktopMouseBinding(binding), !windowMouseBindings.values.contains(binding) {
                windowMouseBindings[action] = binding
            }
        }
    }
}
