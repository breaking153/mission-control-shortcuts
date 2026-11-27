import CoreGraphics
import Foundation
import IOKit.hidsystem

/// Translates Shift + side button to the corresponding macOS Spaces shortcut.
/// Runs within the existing HID tap and stores only the buttons it consumed.
final class DesktopMouseShortcut {
    private static let modifierMask: CGEventFlags = [
        .maskShift, .maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn
    ]

    var bindings = DesktopMouseBindings.defaults
    private var consumedButtons: UInt32 = 0

    static func buttonNumber(in event: CGEvent) -> Int? {
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        return DesktopMouseBindings.supportedButtons.contains(button) ? button : nil
    }

    static func shortcutModifiers(from flags: CGEventFlags) -> MouseShortcutBinding.Modifiers? {
        switch flags.intersection(modifierMask) {
        case .maskShift: .shift
        case .maskCommand: .command
        case [.maskShift, .maskCommand]: .commandShift
        default: nil
        }
    }

    func handle(type: CGEventType, event: CGEvent, recordButton: ((Int, MouseShortcutBinding.Modifiers?) -> Bool)?,
                handleWindowShortcut: ((MouseShortcutBinding, CGPoint) -> Bool)?,
                beforeSwitch: (() -> Void)?) -> Bool {
        guard type == .otherMouseDown || type == .otherMouseDragged || type == .otherMouseUp,
              let button = Self.buttonNumber(in: event) else { return false }
        let mask = UInt32(1) << button
        let isConsumed = consumedButtons & mask != 0
        if type == .otherMouseUp {
            consumedButtons &= ~mask
            return isConsumed
        }
        if isConsumed || type == .otherMouseDragged {
            return isConsumed
        }
        // Capture takes precedence over an existing assignment while a field is armed.
        let modifiers = Self.shortcutModifiers(from: event.flags)
        if recordButton?(button, modifiers) == true {
            consumedButtons |= mask
            return true
        }
        guard let modifiers else { return false }
        let handled: Bool
        if modifiers == .shift, let direction = bindings.direction(for: button) {
            handled = Self.switchDesktop(direction, location: event.location, beforeSwitch: beforeSwitch)
            if handled {
                AppLogger.eventTap.info("Mouse button \(button + 1, privacy: .public) requested adjacent Space")
            }
        } else {
            handled = handleWindowShortcut?(
                MouseShortcutBinding(button: button, modifiers: modifiers),
                event.location
            ) ??
                false
        }
        if handled {
            consumedButtons |= mask
        }
        return handled
    }

    private static func switchDesktop(_ direction: DesktopMouseBindings.Direction, location: CGPoint,
                                      beforeSwitch: (() -> Void)?) -> Bool {
        guard let shortcut = systemShortcut(for: direction),
              let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: shortcut.key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: shortcut.key, keyDown: false)
        else { return false }

        (down.flags, up.flags) = (shortcut.flags, shortcut.flags)
        down.location = location
        up.location = location
        beforeSwitch?()
        // Session delivery lets macOS resolve the native hotkey without
        // feeding the replacement back into MCSC's HID shortcut routes.
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }

    func reset() {
        consumedButtons = 0
    }

    private static func systemShortcut(for direction: DesktopMouseBindings.Direction)
        -> (key: CGKeyCode, flags: CGEventFlags)? {
        let shortcutID = direction == .left ? "79" : "81"
        let defaultKey: CGKeyCode = direction == .left ? 123 : 124
        let shortcuts = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                                  "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        let entry = shortcuts?[shortcutID] as? [String: Any]
        guard entry?["enabled"] as? Bool != false else { return nil }

        guard let value = entry?["value"] as? [String: Any] else {
            return (defaultKey, keyboardFlags(for: defaultKey, modifiers: .maskControl))
        }
        guard let parameters = value["parameters"] as? [Int], parameters.count == 3,
              let key = CGKeyCode(exactly: parameters[1]),
              let flags = UInt64(exactly: parameters[2]) else { return nil }
        return (key, keyboardFlags(for: key, modifiers: CGEventFlags(rawValue: flags)))
    }

    private static func keyboardFlags(for key: CGKeyCode, modifiers: CGEventFlags) -> CGEventFlags {
        var flags = modifiers
        // WindowServer's Space hotkeys expect the same flags a physical arrow
        // reports, including the device-side modifier bits.
        if (123 ... 126).contains(key) {
            flags.formUnion([.maskNumericPad, .maskSecondaryFn])
        }
        if flags.contains(.maskControl) {
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK)))
        }
        if flags.contains(.maskCommand) {
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)))
        }
        if flags.contains(.maskAlternate) {
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK)))
        }
        if flags.contains(.maskShift) {
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK)))
        }
        return flags
    }
}
