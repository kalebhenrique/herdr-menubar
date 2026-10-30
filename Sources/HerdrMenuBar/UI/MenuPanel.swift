import AppKit

// MenuBarExtra exposes no open/closed binding, so this backs up an inert `dismiss`.
// Match by class AND visibility: the other window is the status item, and closing it removes the icon.
@MainActor
enum MenuPanel {
    private static let panelClassMarker = "MenuBarExtra"

    static func close() {
        guard let panel = NSApp.windows.first(where: isMenuBarExtraPanel),
              panel.isVisible
        else { return }

        Log.debug("closing the panel as a fallback")
        panel.close()
    }

    /// MenuBarExtra's window keeps a stale frame when the SwiftUI content shrinks
    /// while the panel is visible (e.g. chats deleted in Herdr drop the list from
    /// the scrolling size down to a few rows): the old height stays and the panel
    /// ends in blank space below the content. Re-fit the frame to the content's
    /// height, keeping the top edge pinned under the status item.
    static func resizeToFit() {
        if let panel = NSApp.windows.first(where: isMenuBarExtraPanel) {
            refit(panel)
            return
        }
        // The class marker can rot across macOS versions; a visible window at
        // the panel's fixed width that is not a status item is the panel.
        let fallback = NSApp.windows.first { window in
            window.isVisible
                && !String(describing: type(of: window)).contains("StatusBar")
                && abs(window.frame.width - 258) < 5
        }
        if let panel = fallback {
            Log.debug("resizeToFit: marker miss, using "
                      + "\(String(describing: type(of: panel))) frame=\(panel.frame)")
            refit(panel)
        } else {
            Log.debug("resizeToFit: no panel window found")
        }
    }

    /// MenuBarExtra's hosting view reports `fittingSize` of zero, so the content
    /// height is measured in SwiftUI with a GeometryReader and stored here.
    @MainActor static var measuredContentHeight: CGFloat = 0

    /// Core refit, usable on any SwiftUI hosting window (debug harness included).
    static func refit(_ panel: NSWindow) {
        guard panel.isVisible else { return }

        var contentHeight = measuredContentHeight
        if contentHeight <= 1, let content = panel.contentView {
            // Plain hosting windows (debug harness) report a real fitting size.
            contentHeight = content.fittingSize.height
        }
        guard contentHeight > 1 else {
            Log.debug("panel refit: no content height yet, frame=\(panel.frame)")
            return
        }

        let frame = panel.frame
        let chrome = frame.height - panel.contentRect(forFrameRect: frame).height
        let newHeight = contentHeight + chrome
        guard abs(newHeight - frame.height) > 0.5 else { return }

        Log.debug("panel refit: measured=\(contentHeight) frame=\(frame) -> h=\(newHeight)")
        panel.setFrame(NSRect(x: frame.minX, y: frame.maxY - newHeight,
                              width: frame.width, height: newHeight), display: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Log.debug("panel refit after 0.5s: frame=\(panel.frame)")
        }
    }

    private static func isMenuBarExtraPanel(_ window: NSWindow) -> Bool {
        String(describing: type(of: window)).contains(panelClassMarker)
    }
}
