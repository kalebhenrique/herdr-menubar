import AppKit

enum TerminalActivator {
    static let herdrBundleID = "dev.herdr.app"

    static func activateHerdrApp() {
        DispatchQueue.main.async {
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: herdrBundleID).first
                ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == "Herdr" }
            app?.activate(options: [.activateAllWindows])
        }
    }
}
