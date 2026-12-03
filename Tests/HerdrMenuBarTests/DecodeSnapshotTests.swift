import XCTest
@testable import HerdrMenuBar

final class DecodeSnapshotTests: XCTestCase {
    private typealias JSONObject = [String: Any]

    func testDecodesHerdrAppSpacesAndAgents() throws {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "name": "herdr-menubar",
                "folder": "/Users/kaleb/work",
                "machine": NSNull(),
                "active": true,
                "tabs": [
                    [
                        "id": "tb1",
                        "name": "1",
                        "active": false,
                        "settled": false,
                        "terminals": [[
                            "terminal": "t16",
                            "pane": "p16",
                            "status": NSNull(),
                            "app": NSNull(),
                            "name": NSNull(),
                            "sub_agents": [],
                        ]],
                    ],
                    [
                        "id": "tb2",
                        "name": "refactor",
                        "active": true,
                        "settled": false,
                        "terminals": [[
                            "terminal": "t17",
                            "pane": "p17",
                            "status": "working",
                            "app": "claude-code",
                            "name": "auth-fix",
                            "sub_agents": [[
                                "terminal": "t18",
                                "pane": NSNull(),
                                "status": "blocked",
                                "app": "codex",
                                "name": "sub",
                                "sub_agents": [],
                            ]],
                        ]],
                    ],
                ],
            ]],
        ]

        let snapshot = HerdrClient.decodeSnapshot(json, terminalCWDs: ["t17": "/Users/kaleb/work/herdr-menubar"])

        XCTAssertEqual(snapshot.workspaces.count, 1)
        XCTAssertEqual(snapshot.workspaces.first?.workspaceID, "sp1")
        XCTAssertEqual(snapshot.workspaces.first?.displayName, "herdr-menubar")

        XCTAssertEqual(snapshot.agents.count, 2)
        let mainAgent = try XCTUnwrap(snapshot.agents.first)
        XCTAssertEqual(mainAgent.terminalID, "t17")
        XCTAssertEqual(mainAgent.paneID, "p17")
        XCTAssertEqual(mainAgent.workspaceID, "sp1")
        XCTAssertEqual(mainAgent.kind, "claude-code")
        XCTAssertEqual(mainAgent.name, "auth-fix")
        XCTAssertEqual(mainAgent.status, .working)
        XCTAssertEqual(mainAgent.cwd, "/Users/kaleb/work/herdr-menubar")

        let subAgent = snapshot.agents[1]
        XCTAssertEqual(subAgent.terminalID, "t18")
        XCTAssertNil(subAgent.paneID)
        XCTAssertEqual(subAgent.status, .blocked)
        XCTAssertEqual(subAgent.cwd, "/Users/kaleb/work")
    }

    func testSkipsNonAgentTerminalsAndDropsMissingTerminalID() {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "name": "work",
                "tabs": [[
                    "id": "tb1",
                    "terminals": [
                        ["terminal": "t1", "status": NSNull()],
                        ["status": "working"],
                    ],
                ]],
            ]],
        ]

        let snapshot = HerdrClient.decodeSnapshot(json)

        XCTAssertTrue(snapshot.agents.isEmpty)
        XCTAssertEqual(snapshot.workspaces.count, 1)
    }

    func testUnknownStatusMapsToUnknown() {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "tabs": [[
                    "id": "tb1",
                    "terminals": [["terminal": "t1", "status": "brand-new-status"]],
                ]],
            ]],
        ]

        let snapshot = HerdrClient.decodeSnapshot(json)

        XCTAssertEqual(snapshot.agents.first?.status, .unknown)
    }

    func testRemoteMachinePrefixesWorkspaceDisplayName() {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "name": "api",
                "machine": "vps",
                "tabs": [],
            ]],
        ]

        let snapshot = HerdrClient.decodeSnapshot(json)

        XCTAssertEqual(snapshot.workspaces.first?.displayName, "vps: api")
    }

    func testEmptyOrMissingSectionsDecodeToEmpty() {
        let snapshot = HerdrClient.decodeSnapshot([:])

        XCTAssertTrue(snapshot.agents.isEmpty)
        XCTAssertTrue(snapshot.workspaces.isEmpty)
    }

    func testDecodesTerminalCWDsFromHcLs() {
        let hcJson: JSONObject = [
            "terminals": [
                ["address": "t17", "cwd": "/Users/kaleb/work/herdr-menubar"],
                ["address": "t18", "cwd": ""],
            ],
        ]

        let cwds = HerdrClient.decodeTerminalCWDs(hcJson)

        XCTAssertEqual(cwds, ["t17": "/Users/kaleb/work/herdr-menubar"])
    }

    // MARK: - Duplicate terminal ids

    func testDuplicateTerminalIDKeepsLastObservation() {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "tabs": [[
                    "id": "tb1",
                    "terminals": [
                        ["terminal": "t1", "status": "working"],
                        ["terminal": "t1", "status": "blocked"],
                    ],
                ]],
            ]],
        ]

        let agents = HerdrClient.decodeSnapshot(json).agents

        XCTAssertEqual(agents.map(\.terminalID), ["t1"])
        XCTAssertEqual(agents.first?.status, .blocked)
    }

    func testDedupePreservesOrderOfDistinctAgents() {
        let json: JSONObject = [
            "spaces": [[
                "id": "sp1",
                "tabs": [[
                    "id": "tb1",
                    "terminals": [
                        ["terminal": "t1", "status": "working"],
                        ["terminal": "t2", "status": "done"],
                        ["terminal": "t1", "status": "blocked"],
                        ["terminal": "t3", "status": "idle"],
                    ],
                ]],
            ]],
        ]

        let agents = HerdrClient.decodeSnapshot(json).agents

        XCTAssertEqual(agents.map(\.terminalID), ["t2", "t1", "t3"])
        XCTAssertEqual(agents.map(\.status), [.done, .blocked, .idle])
    }
}
