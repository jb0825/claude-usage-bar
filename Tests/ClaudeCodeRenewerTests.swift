import Foundation
import Testing
@testable import ClaudeUsageBar

// 실제 claude 대신 시스템 명령을 실행해 네트워크와 키체인 없이 확인한다.
struct ClaudeCodeRenewerTests {
    @Test(arguments: [("/usr/bin/true", true), ("/usr/bin/false", false)])
    func reportsExitStatus(path: String, expected: Bool) async {
        let renewer = ClaudeCodeRenewer(executablePaths: [path], arguments: [])

        #expect(await renewer.renew() == expected)
    }

    @Test func missingExecutableFails() async {
        let renewer = ClaudeCodeRenewer(executablePaths: ["/nonexistent/claude"], arguments: [])

        #expect(await !renewer.renew())
    }

    @Test func usesFirstInstalledExecutable() async {
        let renewer = ClaudeCodeRenewer(
            executablePaths: ["/nonexistent/claude", "/usr/bin/true", "/usr/bin/false"],
            arguments: []
        )

        #expect(await renewer.renew())
    }

    @Test func timeoutTerminatesCommand() async {
        let renewer = ClaudeCodeRenewer(
            executablePaths: ["/bin/sleep"],
            arguments: ["30"],
            timeout: .milliseconds(200)
        )
        let start = ContinuousClock.now

        #expect(await !renewer.renew())
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func cancellationDoesNotInterruptCommand() async {
        let renewer = ClaudeCodeRenewer(executablePaths: ["/bin/sleep"], arguments: ["0.5"])
        let task = Task { await renewer.renew() }

        task.cancel()

        #expect(await task.value)
    }

    // hook이 다시 이 앱을 깨우거나 모델을 호출하는 명령으로 바뀌지 않게 고정한다.
    @Test func defaultCommandSkipsHooksAndModel() {
        #expect(Constants.Renewal.arguments
            == ["-p", "/usage", "--safe-mode", "--no-session-persistence"])
    }
}
