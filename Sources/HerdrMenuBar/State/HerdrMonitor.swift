import AppKit
import Foundation

@MainActor
final class HerdrMonitor: ObservableObject {
    @Published private(set) var agents: [Agent] = []
    @Published private(set) var isConnected = false
    @Published private(set) var lastError: String?
    @Published private var workspaces: [String: Workspace] = [:]

    nonisolated private static let pollInterval: TimeInterval = 2
    nonisolated private static let initialBackoffSeconds: UInt32 = 1
    nonisolated private static let maxBackoffSeconds: UInt32 = 15
    nonisolated private static let threadStackSize = 512 * 1024

    private var monitorThread: Thread?
    private let settings: Settings
    private let notificationPolicy: NotificationPolicy
    nonisolated private let client = HerdrClient()
    private var hasConnectedOnce = false
    private var autoQuitTask: Task<Void, Never>?

    nonisolated(unsafe) private var handoffSequence = 0
    private var lastAppliedSequence = 0

    init(settings: Settings, notifier: Notifier) {
        self.settings = settings
        notificationPolicy = NotificationPolicy(settings: settings, notifier: notifier)
    }

    func start() {
        guard monitorThread == nil else { return }
        let thread = Thread { [weak self] in self?.runPollLoop() }
        thread.name = "herdr.monitor"
        thread.stackSize = Self.threadStackSize
        monitorThread = thread
        thread.start()
    }

    var summaryStatus: AgentStatus {
        for status in [AgentStatus.blocked, .done, .working]
        where agents.contains(where: { $0.status == status }) {
            return status
        }
        return .idle
    }

    var agentsByWorkspace: [(workspace: Workspace, agents: [Agent])] {
        Dictionary(grouping: agents, by: \.workspaceID)
            .map { id, agents in
                (workspaces[id] ?? Workspace(workspaceID: id, label: nil, number: nil),
                 agents.sorted(by: Self.ordering))
            }
            .sorted { Self.spaceOrdering($0.workspace, $1.workspace) }
    }

    // MARK: - Background polling

    nonisolated private func runPollLoop() {
        var backoff = Self.initialBackoffSeconds
        while true {
            do {
                handoffSequence += 1
                let sequence = handoffSequence
                let snapshot = try client.snapshot()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.markConnected()
                    self.apply(snapshot, sequence: sequence)
                }
                backoff = Self.initialBackoffSeconds
                Thread.sleep(forTimeInterval: Self.pollInterval)
            } catch {
                reportDisconnected(error)
                sleep(backoff)
                backoff = min(backoff * 2, Self.maxBackoffSeconds)
            }
        }
    }

    private func markConnected() {
        isConnected = true
        lastError = nil
        hasConnectedOnce = true
        autoQuitTask?.cancel()
        autoQuitTask = nil
    }

    nonisolated private func reportDisconnected(_ error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        Log.debug("herdr-app poll failed: \(message)")
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isConnected = false
            self.lastError = message
            if self.hasConnectedOnce && self.settings.quitOnServerStop {
                self.scheduleAutoQuit()
            }
        }
    }

    private func scheduleAutoQuit() {
        guard autoQuitTask == nil else { return }
        Log.debug("Herdr connection lost after active session; scheduling auto-quit in 3 seconds")
        autoQuitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, !self.isConnected, self.settings.quitOnServerStop else { return }
            Log.debug("terminating app because Herdr stopped")
            NSApplication.shared.terminate(nil)
        }
    }

    // MARK: - State application

    private func apply(_ snapshot: Snapshot, sequence: Int) {
        guard sequence > lastAppliedSequence else { return }
        lastAppliedSequence = sequence
        let byID = Dictionary(snapshot.workspaces.map { ($0.workspaceID, $0) },
                              uniquingKeysWith: { _, latest in latest })
        if workspaces != byID { workspaces = byID }
        replaceAgents(snapshot.agents)
    }

    private func replaceAgents(_ incoming: [Agent]) {
        let sorted = incoming.sorted(by: Self.ordering)
        // Republishing an identical list restarts the panel's animations.
        guard sorted != agents else { return }

        let previousStatuses = Dictionary(agents.map { ($0.terminalID, $0.status) },
                                          uniquingKeysWith: { _, latest in latest })
        agents = sorted
        Log.debug("agent list changed (\(sorted.count) agents)")
        announceTransitions(since: previousStatuses)
    }

    private func announceTransitions(since previousStatuses: [String: AgentStatus]) {
        for agent in agents {
            guard let previous = previousStatuses[agent.terminalID], previous != agent.status else {
                continue
            }
            announce(agent, from: previous)
        }
    }

    private func announce(_ agent: Agent, from previous: AgentStatus) {
        notificationPolicy.announce(agent, from: previous,
                                    workspaceName: workspaces[agent.workspaceID]?.displayName)
    }

    // MARK: - Ordering

    /// Order never depends on status, so the row under the cursor doesn't move
    /// when an agent changes state; colour carries urgency instead.
    nonisolated private static func ordering(_ a: Agent, _ b: Agent) -> Bool {
        if a.workspaceID != b.workspaceID { return a.workspaceID < b.workspaceID }
        if a.order != b.order { return a.order < b.order }
        return a.terminalID < b.terminalID
    }

    nonisolated private static func spaceOrdering(_ a: Workspace, _ b: Workspace) -> Bool {
        let left = a.number ?? .max
        let right = b.number ?? .max
        if left != right { return left < right }
        return a.workspaceID < b.workspaceID
    }
}
