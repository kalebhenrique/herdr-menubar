import Foundation

enum HerdrClientError: Error, LocalizedError {
    case binaryNotFound(String)
    case commandFailed(String)
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name): return "\(name) not found"
        case .commandFailed(let message): return message
        case .invalidOutput(let message): return message
        }
    }
}

// Internal so the test target can build fixture payloads for the decoders.
typealias JSONObject = [String: Any]

struct HerdrClient {
    func snapshot() throws -> Snapshot {
        guard let herdrApp = Executables.locate("herdr-app") else {
            throw HerdrClientError.binaryNotFound("herdr-app")
        }
        let data = try Self.run(herdrApp, arguments: ["ls"])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? JSONObject else {
            throw HerdrClientError.invalidOutput("herdr-app ls returned invalid JSON")
        }
        let cwds = fetchTerminalCWDs()
        return Self.decodeSnapshot(json, terminalCWDs: cwds)
    }

    func focus(paneID: String?, terminalID: String) throws {
        guard let herdrApp = Executables.locate("herdr-app") else {
            throw HerdrClientError.binaryNotFound("herdr-app")
        }
        if let paneID, !paneID.isEmpty {
            try Self.run(herdrApp, arguments: ["do", "pane.focus", "--pane", paneID])
        } else {
            try Self.run(herdrApp, arguments: ["do", "terminal.peek", "--terminal", terminalID])
        }
    }

    private func fetchTerminalCWDs() -> [String: String] {
        guard let hc = Executables.locate("hc"),
              let data = try? Self.run(hc, arguments: ["ls", "--json"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? JSONObject
        else { return [:] }
        return Self.decodeTerminalCWDs(json)
    }

    @discardableResult
    private static func run(_ executablePath: String, arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errText = String(decoding: errData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let outText = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let message = errText.isEmpty ? (outText.isEmpty ? "herdr-app exited with \(process.terminationStatus)" : outText) : errText
            throw HerdrClientError.commandFailed(message)
        }
        return data
    }

    // Internal so the test target can exercise the pure decoding logic.
    static func decodeSnapshot(_ json: JSONObject, terminalCWDs: [String: String] = [:]) -> Snapshot {
        let rawSpaces = json["spaces"] as? [JSONObject] ?? []
        var workspaces: [Workspace] = []
        var agents: [Agent] = []
        var order = 0

        for (index, space) in rawSpaces.enumerated() {
            guard let spaceID = space["id"] as? String else { continue }
            let spaceFolder = space["folder"] as? String
            let workspace = Workspace(
                workspaceID: spaceID,
                label: space["name"] as? String,
                number: index,
                machine: space["machine"] as? String
            )
            workspaces.append(workspace)

            let tabs = space["tabs"] as? [JSONObject] ?? []
            for tab in tabs {
                let tabName = tab["name"] as? String
                let terminals = tab["terminals"] as? [JSONObject] ?? []
                collectAgents(
                    from: terminals,
                    spaceID: spaceID,
                    spaceFolder: spaceFolder,
                    tabName: tabName,
                    terminalCWDs: terminalCWDs,
                    order: &order,
                    into: &agents
                )
            }
        }

        return Snapshot(
            agents: dedupeByTerminalID(agents),
            workspaces: workspaces
        )
    }

    static func decodeTerminalCWDs(_ json: JSONObject) -> [String: String] {
        let terminals = json["terminals"] as? [JSONObject] ?? []
        var result: [String: String] = [:]
        for terminal in terminals {
            if let address = terminal["address"] as? String,
               let cwd = terminal["cwd"] as? String,
               !cwd.isEmpty {
                result[address] = cwd
            }
        }
        return result
    }

    private static func collectAgents(
        from terminals: [JSONObject],
        spaceID: String,
        spaceFolder: String?,
        tabName: String?,
        terminalCWDs: [String: String],
        order: inout Int,
        into agents: inout [Agent]
    ) {
        for terminal in terminals {
            if let terminalID = terminal["terminal"] as? String,
               let rawStatus = terminal["status"] as? String,
               !rawStatus.isEmpty {
                let currentOrder = order
                order += 1
                let paneID = terminal["pane"] as? String
                let cwd = terminalCWDs[terminalID] ?? spaceFolder
                agents.append(Agent(
                    terminalID: terminalID,
                    paneID: paneID,
                    workspaceID: spaceID,
                    kind: terminal["app"] as? String ?? "",
                    name: terminal["name"] as? String,
                    status: AgentStatus(raw: rawStatus),
                    title: tabName,
                    cwd: cwd,
                    order: currentOrder
                ))
            }

            if let subAgents = terminal["sub_agents"] as? [JSONObject], !subAgents.isEmpty {
                collectAgents(
                    from: subAgents,
                    spaceID: spaceID,
                    spaceFolder: spaceFolder,
                    tabName: tabName,
                    terminalCWDs: terminalCWDs,
                    order: &order,
                    into: &agents
                )
            }
        }
    }

    /// Keeps the last observation if a terminal id appears more than once.
    static func dedupeByTerminalID(_ agents: [Agent]) -> [Agent] {
        let lastIndex = Dictionary(agents.enumerated().map { ($0.element.terminalID, $0.offset) },
                                   uniquingKeysWith: { _, latest in latest })
        guard lastIndex.count != agents.count else { return agents }
        return agents.enumerated().compactMap { index, agent in
            lastIndex[agent.terminalID] == index ? agent : nil
        }
    }
}
