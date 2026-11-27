import Cocoa

/// Shortcuts settings pane: tab strip, window chrome, app actions, and sizing
/// controls, grouped into Tab, Window, App, and Sizing sections. Each row's
/// recorder field shows its assigned combination. An action is active
/// while a combination is assigned.
final class ShortcutsPane: MCSCSettingsPane {
    /// Recorder fields keyed by the action they configure. `refresh()` reads
    /// state back into these.
    private var recorders: [RoutedAction: ShortcutRecorderField] = [:]
    private var desktopRecorders: [DesktopMouseBindings.Direction: ShortcutRecorderField] = [:]
    private var smartTabCloseCheckbox: NSButton?

    override func loadView() {
        view = NSView()

        let layoutView = SettingsLayoutView()
        layoutView.install(in: view)

        buildTabSection(on: layoutView)
        buildWindowSection(on: layoutView)
        buildDesktopSection(on: layoutView)
        buildAppSection(on: layoutView)
        buildSizingSection(on: layoutView)

        sizePaneToFitContent(minimumWidth: Self.minimumPaneWidth)
        installScrollingViewport()
        viewModel.onMouseButtonRecording = { [weak self] button, modifiers in
            guard let self else { return false }
            return desktopRecorders.values.contains { $0.recordMouseButton(button, modifiers: modifiers) }
                || recorders.values.contains { $0.recordMouseButton(button, modifiers: modifiers) }
        }
        refresh()
    }

    /// Tab section: tab-targeted shortcuts and smart tab closing.
    private func buildTabSection(on layoutView: SettingsLayoutView) {
        let tabSection = layoutView.addColumnSection(label: "Tab", itemColumnMaximumWidth: 340)
        smartTabCloseCheckbox = tabSection.addDescribedCheckbox(
            title: "Close Tab Before Window",
            description: "When enabled, Close Window and Close Tab share a shortcut and try closing tabs first. "
                + "When disabled, both actions can have separate shortcuts.",
            target: self,
            action: #selector(toggleSmartTabClose(_:))
        )

        recorders[.closeTab] = addShortcutRow(
            section: tabSection, mode: .closeTab, title: "Close Tab", action: .closeTab
        )
        recorders[.newTab] = addShortcutRow(
            section: tabSection, mode: .newTab, title: "New Tab", action: .newTab
        )
        recorders[.reopenTab] = addShortcutRow(
            section: tabSection, mode: .reopenTab, title: "Reopen Tab", action: .reopenTab
        )
        tabSection.addDescriptionLabel(
            "Acts on the tab bar of the window under the cursor."
        )

        layoutView.addSeparatorSection()
    }

    /// Window section: window controls and desktop navigation.
    private func buildWindowSection(on layoutView: SettingsLayoutView) {
        let windowSection = layoutView.addColumnSection(label: "Window", itemColumnMaximumWidth: 340)
        recorders[.close] = addShortcutRow(
            section: windowSection, mode: .close, title: "Close", action: .close, allowsMouse: true
        )
        recorders[.minimize] = addShortcutRow(
            section: windowSection, mode: .minimize, title: "Minimize", action: .minimize, allowsMouse: true
        )
        recorders[.fullscreen] = addShortcutRow(
            section: windowSection, mode: .fullscreen, title: "Full Screen", action: .fullscreen, allowsMouse: true
        )
        recorders[.moveNextDesktop] = addShortcutRow(
            section: windowSection, mode: .spaceRight, title: "Move Window Right", action: .moveNextDesktop,
            allowsMouse: true
        )
        recorders[.movePreviousDesktop] = addShortcutRow(
            section: windowSection, mode: .spaceLeft, title: "Move Window Left", action: .movePreviousDesktop,
            allowsMouse: true
        )
        windowSection.addDescriptionLabel(
            "Click a field to record ⌘+Key or a middle or side mouse button with ⌘ or ⇧. Press Delete to clear."
        )

        layoutView.addSeparatorSection()
    }

    private func buildDesktopSection(on layoutView: SettingsLayoutView) {
        let section = layoutView.addColumnSection(label: "Desktop", itemColumnMaximumWidth: 340)
        for direction in DesktopMouseBindings.Direction.allCases {
            let isLeft = direction == .left
            let recorder = ShortcutRecorderField(mouseMode: .desktop)
            addRecorderRow(section: section, mode: isLeft ? .spaceLeft : .spaceRight,
                           title: isLeft ? "Switch Left" : "Switch Right", recorder: recorder)
            recorder.onMouseChange = { [weak self] binding in
                guard let self else { return false }
                viewModel.config.setDesktopMouseButton(binding?.button, for: direction)
                refresh()
                return true
            }
            desktopRecorders[direction] = recorder
        }
        section.addDescriptionLabel("Click a field, then press a middle or side button. Hold Shift to switch desktops.")
        layoutView.addSeparatorSection()
    }

    /// App section: app-level actions (quit, hide, unminimize, and new window).
    private func buildAppSection(on layoutView: SettingsLayoutView) {
        let appSection = layoutView.addColumnSection(label: "App", itemColumnMaximumWidth: 340)
        recorders[.quit] = addShortcutRow(
            section: appSection, mode: .quit, title: "Quit", action: .quit
        )
        recorders[.hide] = addShortcutRow(
            section: appSection, mode: .hide, title: "Hide", action: .hide
        )
        recorders[.unminimizeAll] = addShortcutRow(
            section: appSection, mode: .unminimizeAll, title: "Unminimize", action: .unminimizeAll
        )
        recorders[.newWindow] = addShortcutRow(
            section: appSection, mode: .newWindow, title: "New Window", action: .newWindow
        )
        appSection.addDescriptionLabel(
            "Acts on the app under the cursor or Dock icon. Click a field and press ⌘+Key, with optional Shift. Press Delete to clear."
        )

        layoutView.addSeparatorSection()
    }

    /// Sizing section: window resizing shortcuts.
    private func buildSizingSection(on layoutView: SettingsLayoutView) {
        let sizingSection = layoutView.addColumnSection(label: "Sizing", itemColumnMaximumWidth: 340)
        recorders[.fillScreen] = addShortcutRow(
            section: sizingSection, mode: .maximize, title: "Fill Screen", action: .fillScreen
        )
        recorders[.reasonableSize] = addShortcutRow(
            section: sizingSection, mode: .reasonable, title: "Small and Center", action: .reasonableSize
        )
        recorders[.makeLarger] = addShortcutRow(
            section: sizingSection, mode: .maximize, title: "Larger", action: .makeLarger
        )
        recorders[.makeSmaller] = addShortcutRow(
            section: sizingSection, mode: .makeSmaller, title: "Smaller", action: .makeSmaller
        )
        recorders[.leftCycleSnap] = addShortcutRow(
            section: sizingSection, mode: .leftCycleSnap, title: "Left Cycle Snap", action: .leftCycleSnap
        )
        recorders[.rightCycleSnap] = addShortcutRow(
            section: sizingSection, mode: .rightCycleSnap, title: "Right Cycle Snap", action: .rightCycleSnap
        )
        sizingSection.addDescriptionLabel(
            "Resizes the window under the cursor. Assign shortcuts here or trigger them with gestures."
        )

        layoutView.addSeparatorSection()

        layoutView.addButtonSection(title: "Restore Defaults",
                                    alignment: .trailing,
                                    widthMode: .contentBlock,
                                    target: self,
                                    action: #selector(restoreShortcutDefaults(_:)))
    }

    override func refresh() {
        smartTabCloseCheckbox?.state = viewModel.isSmartTabCloseEnabled ? .on : .off
        for (action, recorder) in recorders {
            recorder.binding = viewModel.config.binding(for: action)
            recorder.mouseBinding = viewModel.config.windowMouseBindings[action]
        }
        for (direction, recorder) in desktopRecorders {
            recorder.mouseBinding = viewModel.config.desktopMouseBindings[direction].map {
                MouseShortcutBinding(button: $0, modifiers: .shift)
            }
        }
    }

    @objc private func toggleSmartTabClose(_ sender: NSButton) {
        viewModel.isSmartTabCloseEnabled = sender.state == .on
        refresh()
    }
}

typealias WindowShortcutsPane = ShortcutsPane
