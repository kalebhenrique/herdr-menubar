import AppKit
import UserNotifications

@MainActor
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    private static let jumpActionID = "HERDR_JUMP"
    private static let categoryID = "HERDR_AGENT"
    nonisolated private static let paneIDKey = "pane_id"
    nonisolated private static let terminalIDKey = "terminal_id"

    // Serial, so notification order is preserved and the blocking
    // `waitUntilExit` in launch is harmless.
    nonisolated private static let postQueue = DispatchQueue(label: "herdr-menubar.notify",
                                                             qos: .utility)

    private var isAuthorized = false

    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([Self.agentCategory()])
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                Log.error("notification auth failed: \(error.localizedDescription)")
            }
            Log.debug("notification authorization granted=\(granted)")
            Task { @MainActor [weak self] in self?.isAuthorized = granted }
        }
    }

    // UNUserNotificationCenter refuses ad-hoc signed apps (the normal local build),
    // so fall back to terminal-notifier / AppleScript.
    func notify(title: String, body: String, paneID: String?, terminalID: String, sound: Bool) {
        if isAuthorized {
            postUserNotification(title: title, body: body, paneID: paneID,
                                 terminalID: terminalID, sound: sound)
            return
        }
        Self.postQueue.async {
            if !Self.postViaTerminalNotifier(title: title, body: body, paneID: paneID,
                                             terminalID: terminalID, sound: sound) {
                Log.debug("falling back to AppleScript notification")
                Self.postViaAppleScript(title: title, body: body)
            }
        }
    }

    private static func agentCategory() -> UNNotificationCategory {
        let jump = UNNotificationAction(
            identifier: jumpActionID,
            title: "Jump to pane",
            options: [.foreground])
        return UNNotificationCategory(identifier: categoryID, actions: [jump],
                                      intentIdentifiers: [], options: [])
    }

    private func postUserNotification(title: String, body: String, paneID: String?,
                                      terminalID: String, sound: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = Self.categoryID
        var userInfo: [AnyHashable: Any] = [Self.terminalIDKey: terminalID]
        if let paneID { userInfo[Self.paneIDKey] = paneID }
        content.userInfo = userInfo
        if sound { content.sound = .default }

        let request = UNNotificationRequest(
            identifier: "herdr-\(terminalID)-\(UUID().uuidString)",
            content: content,
            trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated private static func postViaTerminalNotifier(
        title: String, body: String, paneID: String?, terminalID: String, sound: Bool
    ) -> Bool {
        guard let tool = Executables.locate("terminal-notifier") else { return false }

        var arguments = ["-title", title, "-message", body.isEmpty ? " " : body]
        if let command = jumpShellCommand(paneID: paneID, terminalID: terminalID) {
            arguments += ["-execute", command]
        }
        if sound { arguments += ["-sound", "default"] }

        do {
            try Self.launch(tool, arguments: arguments)
            Log.debug("posted via terminal-notifier")
            return true
        } catch {
            Log.debug("terminal-notifier failed: \(error.localizedDescription)")
            return false
        }
    }

    // Internal so the test target can check the quoting of the assembled command.
    // Every interpolated value is single-quoted: terminal-notifier runs `-execute`
    // through a shell, and the pane/terminal id comes from Herdr's JSON.
    nonisolated static func jumpShellCommand(paneID: String?, terminalID: String) -> String? {
        guard let herdrApp = Executables.locate("herdr-app") else { return nil }
        let command: String
        if let paneID, !paneID.isEmpty {
            command = "\(ShellQuoting.quoted(herdrApp)) do pane.focus --pane \(ShellQuoting.quoted(paneID))"
        } else {
            command = "\(ShellQuoting.quoted(herdrApp)) do terminal.peek --terminal \(ShellQuoting.quoted(terminalID))"
        }
        return "\(command); /usr/bin/open -b \(ShellQuoting.quoted(TerminalActivator.herdrBundleID))"
    }

    // Cannot carry a click action, but still gets the message across.
    nonisolated private static func postViaAppleScript(title: String, body: String) {
        try? Self.launch("/usr/bin/osascript", arguments: [
            "-e", "on run argv",
            "-e", "display notification (item 2 of argv) with title (item 1 of argv)",
            "-e", "end run",
            title, body,
        ])
    }

    nonisolated private static func launch(_ executablePath: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        try process.run()
        // Blocking is fine on the post queue, and keeping the Process alive until
        // exit reaps the child instead of leaving a zombie per notification.
        process.waitUntilExit()
    }

    // Present even while the app is frontmost; it has no windows of its own.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let paneID = userInfo[Self.paneIDKey] as? String
        let terminalID = userInfo[Self.terminalIDKey] as? String
        Task { @MainActor in
            if let terminalID {
                PaneNavigator.jump(to: paneID, terminalID: terminalID)
            }
            completionHandler()
        }
    }
}
