import Foundation

// A GUI app's PATH does not include ~/.local/bin or Homebrew, so tools are looked up in fixed locations.
enum Executables {
    private static var searchDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
        ]
    }

    static func locate(_ program: String) -> String? {
        let envKey = program.uppercased().replacingOccurrences(of: "-", with: "_") + "_BIN"
        if let override = ProcessInfo.processInfo.environment[envKey],
           !override.isEmpty,
           FileManager.default.isExecutableFile(atPath: override) {
            return override
        }

        if let found = searchDirectories
            .map({ "\($0)/\(program)" })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }

        if program == "herdr-app" {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let bundleCandidates = [
                "\(home)/Applications/Herdr.app/Contents/MacOS/Herdr",
                "/Applications/Herdr.app/Contents/MacOS/Herdr",
            ]
            return bundleCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
        }

        return nil
    }
}
