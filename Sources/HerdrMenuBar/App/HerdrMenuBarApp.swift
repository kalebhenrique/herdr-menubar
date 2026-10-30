import SwiftUI

@main
struct HerdrMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var iconAnimator = IconAnimator()
    @StateObject private var settings: Settings
    @StateObject private var notifier: Notifier
    @StateObject private var monitor: HerdrMonitor

    init() {
        if ShellIntegration.handleCommandLine(CommandLine.arguments) {
            exit(0)
        }

        let settings = Settings()
        let notifier = Notifier()
        let monitor = HerdrMonitor(settings: settings, notifier: notifier)
        _settings = StateObject(wrappedValue: settings)
        _notifier = StateObject(wrappedValue: notifier)
        _monitor = StateObject(wrappedValue: monitor)

        // MenuBarExtra builds its content only when the panel opens, so launch
        // work goes through the delegate instead.
        AppDelegate.onLaunch = {
            notifier.requestAuthorization()
            monitor.start()
        }

        // Debug harness: host the real MenuContent in a plain window so the
        // panel resize can be exercised without clicking the status item.
        if ProcessInfo.processInfo.environment["HERDR_MENUBAR_HARNESS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated {
                    HarnessWindow.show(monitor: monitor, settings: settings)
                }
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environmentObject(monitor)
                .environmentObject(settings)
        } label: {
            Image(nsImage: StatusIcon.image(for: monitor.summaryStatus,
                                            connected: monitor.isConnected,
                                            phase: iconAnimator.phase))
        }
        .onChange(of: monitor.summaryStatus, initial: true) { _, _ in updateIconAnimation() }
        .onChange(of: monitor.isConnected, initial: true) { _, _ in updateIconAnimation() }
        .menuBarExtraStyle(.window)
    }

    private func updateIconAnimation() {
        let status = monitor.summaryStatus
        iconAnimator.running = (status == .working || status == .blocked)
            && monitor.isConnected
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// Debug window hosting the real MenuContent (HERDR_MENUBAR_HARNESS=1).
@MainActor
enum HarnessWindow {
    static weak var active: NSWindow?

    static func show(monitor: HerdrMonitor, settings: Settings) {
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 500, width: 258, height: 120),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Herdr harness"
        window.contentView = NSHostingView(
            rootView: MenuContent()
                .environmentObject(monitor)
                .environmentObject(settings))
        window.makeKeyAndOrderFront(nil)
        active = window
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var onLaunch: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated { AppDelegate.onLaunch?() }
    }
}
