import Foundation

struct Workspace: Identifiable, Equatable {
    let workspaceID: String
    var label: String?
    var number: Int?
    var machine: String?

    var id: String { workspaceID }

    var displayName: String {
        let base: String
        if let label, !label.isEmpty {
            base = label
        } else if let number {
            base = "space \(number + 1)"
        } else {
            base = workspaceID
        }
        if let machine, !machine.isEmpty {
            return "\(machine): \(base)"
        }
        return base
    }
}
