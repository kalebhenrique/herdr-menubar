import Foundation

/// Installs a user LaunchAgent that watches `herdr-app.sock` so Herdr Menu Bar
/// starts automatically in the background whenever `Herdr.app` is opened
/// (from Spotlight, Dock, Finder, or the CLI).
enum HerdrAutoLaunch {
    static let label = "io.github.aditya24sharma.herdr-menubar.launcher"
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "io.github.aditya24sharma.herdr-menubar"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
            .appendingPathComponent("\(label).plist")
    }

    static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/herdr-app/herdr-app.sock")
            .path
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func install() throws {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let script = "[ -S \"\(socketPath)\" ] && /usr/bin/open -b \(bundleIdentifier) -g"
        let plist: [String: Any] = [
            "Label": label,
            "WatchPaths": [socketPath],
            "ProgramArguments": ["/bin/sh", "-c", script],
            "RunAtLoad": false,
        ]

        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)

        let domain = "gui/\(getuid())"
        _ = try? runLaunchctl(["bootout", domain, plistURL.path])
        try runLaunchctl(["bootstrap", domain, plistURL.path])
    }

    static func uninstall() throws {
        let domain = "gui/\(getuid())"
        _ = try? runLaunchctl(["bootout", domain, plistURL.path])
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    @discardableResult
    private static func runLaunchctl(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
