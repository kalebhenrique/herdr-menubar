import XCTest
@testable import HerdrMenuBar

final class ShellQuotingTests: XCTestCase {
    func testQuotesPlainString() {
        XCTAssertEqual(ShellQuoting.quoted("abc"), "'abc'")
    }

    func testQuotesEmptyString() {
        XCTAssertEqual(ShellQuoting.quoted(""), "''")
    }

    func testEscapesEmbeddedSingleQuote() {
        XCTAssertEqual(ShellQuoting.quoted("w'12"), "'w'\\''12'")
    }

    func testShellMetacharactersStayLiteral() {
        let dangerous = "p1; rm -rf ~ && echo $HOME `id`"
        let quoted = ShellQuoting.quoted(dangerous)

        XCTAssertEqual(quoted, "'\(dangerous)'")
        // The escaped form must not contain an unescaped semicolon outside quotes.
        XCTAssertFalse(quoted.hasPrefix("p1;"))
    }

    func testValueWithSingleQuoteRoundTripsThroughSh() throws {
        let value = "w3Y:p1;2 it's"
        let script = "printf %s \(ShellQuoting.quoted(value))"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        XCTAssertEqual(String(decoding: data, as: UTF8.self), value)
        XCTAssertEqual(process.terminationStatus, 0)
    }

    // MARK: - Jump command assembly

    func testJumpShellCommandQuotesPaneID() throws {
        guard let herdrApp = Executables.locate("herdr-app") else {
            throw XCTSkip("herdr-app is not installed; the command shape cannot be checked")
        }

        let command = try XCTUnwrap(
            Notifier.jumpShellCommand(paneID: "p12; touch /tmp/pwned", terminalID: "t12")
        )

        XCTAssertTrue(command.hasPrefix("\(ShellQuoting.quoted(herdrApp)) do pane.focus --pane '"))
        XCTAssertTrue(command.contains("p12; touch /tmp/pwned'"))
        XCTAssertTrue(command.contains("/usr/bin/open -b 'dev.herdr.app'"))
    }

    func testJumpShellCommandFallsBackToTerminalPeekWithoutPaneID() throws {
        guard let herdrApp = Executables.locate("herdr-app") else {
            throw XCTSkip("herdr-app is not installed; the command shape cannot be checked")
        }

        let command = try XCTUnwrap(
            Notifier.jumpShellCommand(paneID: nil, terminalID: "t18; id")
        )

        XCTAssertTrue(command.hasPrefix("\(ShellQuoting.quoted(herdrApp)) do terminal.peek --terminal '"))
        XCTAssertTrue(command.contains("t18; id'"))
    }

    func testJumpShellCommandReturnsNilWithoutHerdrApp() throws {
        let command = Notifier.jumpShellCommand(paneID: "p1", terminalID: "t1")
        if Executables.locate("herdr-app") == nil {
            XCTAssertNil(command)
        } else {
            XCTAssertNotNil(command)
        }
    }
}
