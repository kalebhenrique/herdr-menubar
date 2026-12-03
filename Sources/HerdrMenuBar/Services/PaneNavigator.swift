import AppKit

enum PaneNavigator {
    private static let jumpQueue = DispatchQueue(label: "herdr-menubar.pane-jump",
                                                 qos: .userInitiated)

    static func jump(to paneID: String?, terminalID: String) {
        jumpQueue.async {
            do {
                try HerdrClient().focus(paneID: paneID, terminalID: terminalID)
            } catch {
                Log.error("pane.focus failed: \(error.localizedDescription)")
            }
            TerminalActivator.activateHerdrApp()
        }
    }
}
