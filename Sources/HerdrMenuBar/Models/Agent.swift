import Foundation

struct Agent: Identifiable, Equatable {
    let terminalID: String
    let paneID: String?
    let workspaceID: String
    var kind: String
    var name: String?
    var status: AgentStatus
    var title: String?
    var cwd: String?
    var order: Int = 0

    var id: String { terminalID }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        if !kind.isEmpty { return kind }
        if let title {
            let cleaned = ActivityGlyph.stripLeading(from: title)
            if !cleaned.isEmpty { return cleaned }
        }
        return terminalID
    }

    var displayPath: String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        return (cwd as NSString).abbreviatingWithTildeInPath
    }
}
