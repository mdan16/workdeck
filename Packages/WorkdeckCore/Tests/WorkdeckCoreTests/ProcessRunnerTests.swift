import Foundation
import Testing
@testable import WorkdeckCore

struct ProcessRunnerTests {
    @Test func passesArgumentsUnchanged() async throws {
        // 「ド」が濁点を分けた形（e3 83 88 e3 82 99）にならず、e3 83 89 のまま届くこと
        let script = #"[ "$(printf %s "$1" | od -An -tx1 | tr -d ' \n')" = e38389 ]"#
        #expect(try await ProcessRunner.run("/bin/sh", ["-c", script, "sh", "ド"]) == 0)
    }

    @Test func returnsExitStatus() async throws {
        #expect(try await ProcessRunner.run("/bin/sh", ["-c", "exit 3"]) == 3)
    }

    @Test func throwsWhenMissing() async {
        await #expect(throws: POSIXError.self) {
            try await ProcessRunner.run("/nonexistent/command", [])
        }
    }
}
