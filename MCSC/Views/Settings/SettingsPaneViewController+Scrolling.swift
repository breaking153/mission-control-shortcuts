import Cocoa

extension SettingsPaneViewController {
    func refreshScrollingViewport() {
        guard let scrollView = view as? SettingsPaneScrollView else { return }
        let viewportSize = scrollingViewportSize(for: scrollView.contentSizeBeforeScrolling)
        guard viewportSize != scrollView.preferredViewportSize else { return }
        scrollView.preferredViewportSize = viewportSize
        scrollView.setFrameSize(viewportSize)
        capturePreferredPaneSize()
        minimumPaneSize = viewportSize
        tabViewController?.invalidateCachedSize(for: self)
    }

    func installScrollingViewport() {
        let documentView = view
        let contentSize = preferredPaneSize ?? documentView.frame.size
        let scrollView = SettingsPaneScrollView(
            contentSize: contentSize,
            viewportSize: scrollingViewportSize(for: contentSize)
        )
        documentView.autoresizingMask = [.width]
        scrollView.documentView = documentView
        view = scrollView
        scrollView.layoutSubtreeIfNeeded()
        // The existing document uses AppKit's bottom-up coordinates.
        scrollView.contentView.scroll(to: NSPoint(
            x: 0,
            y: max(0, documentView.bounds.height - scrollView.contentSize.height)
        ))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        capturePreferredPaneSize()
        minimumPaneSize = scrollView.preferredViewportSize
    }

    private func scrollingViewportSize(for contentSize: NSSize) -> NSSize {
        let window = view.window ?? tabViewController?.view.window
        guard let screen = window?.screen ?? NSScreen.main else { return contentSize }
        let availableRect: NSRect = if let window {
            window.contentRect(forFrameRect: screen.visibleFrame)
        } else {
            NSWindow.contentRect(
                forFrameRect: screen.visibleFrame,
                styleMask: [.titled, .closable]
            )
        }
        return NSSize(width: contentSize.width, height: min(contentSize.height, max(1, availableRect.height)))
    }
}

/// Gives the root pane a measured viewport size without constraining its document height.
private final class SettingsPaneScrollView: NSScrollView {
    let contentSizeBeforeScrolling: NSSize
    var preferredViewportSize: NSSize {
        didSet { invalidateIntrinsicContentSize() }
    }

    init(contentSize: NSSize, viewportSize: NSSize) {
        contentSizeBeforeScrolling = contentSize
        preferredViewportSize = viewportSize
        super.init(frame: NSRect(origin: .zero, size: viewportSize))
        borderType = .noBorder
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        horizontalScrollElasticity = .none
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override var intrinsicContentSize: NSSize {
        preferredViewportSize
    }
}
