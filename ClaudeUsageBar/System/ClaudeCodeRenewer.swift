import Foundation
import os

protocol CredentialRenewing: Sendable {
    /// 갱신 명령이 정상 종료했는지 돌려준다. 실제 갱신 여부는 키체인을 다시 읽어 확인해야 한다.
    func renew() async -> Bool
}

// 앱이 refresh 요청을 직접 보내면 refresh token이 교체되어 Claude Code가 로그아웃될 수 있다.
// 그래서 모델을 호출하지 않는 `/usage`를 Claude Code로 실행해 갱신과 저장을 모두 맡긴다.
actor ClaudeCodeRenewer: CredentialRenewing {
    private static let logger = Logger(
        subsystem: Constants.Logging.subsystem,
        category: "ClaudeCodeRenewer"
    )

    private let executablePaths: [String]
    private let arguments: [String]
    private let timeout: Duration
    private var isRunning = false

    init(
        executablePaths: [String] = Constants.Renewal.executablePaths,
        arguments: [String] = Constants.Renewal.arguments,
        timeout: Duration = Constants.Renewal.timeout
    ) {
        self.executablePaths = executablePaths
        self.arguments = arguments
        self.timeout = timeout
    }

    func renew() async -> Bool {
        guard !isRunning else { return false }
        guard let executable = executableURL() else {
            Self.logger.info("renewal skipped: claude not found")
            return false
        }

        isRunning = true
        defer { isRunning = false }
        let succeeded = await run(makeProcess(executable: executable))
        Self.logger.info("renewal finished: success=\(succeeded, privacy: .public)")
        return succeeded
    }

    private func executableURL() -> URL? {
        executablePaths
            .map { NSString(string: $0).expandingTildeInPath }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    private func makeProcess(executable: URL) -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        // 특정 프로젝트의 설정을 읽지 않도록 임시 폴더에서 실행한다.
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment = [
            "HOME": NSHomeDirectory(),
            "USER": NSUserName(),
            "LOGNAME": NSUserName(),
            "TMPDIR": NSTemporaryDirectory(),
            "PATH": Constants.Renewal.searchPath,
        ]
        // 출력에는 계정 사용 정보가 있으므로 읽거나 남기지 않는다.
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        return process
    }

    // 토큰 교체 도중 종료하면 새 토큰이 저장되지 않아 로그아웃될 수 있다.
    // 작업이 취소돼도 명령은 끝까지 두고, 제한 시간을 넘겼을 때만 종료한다.
    private func run(_ process: Process) async -> Bool {
        let timeoutTask = Task.detached { [timeout] in
            try await Task.sleep(for: timeout)
            guard process.isRunning else { return }
            process.terminate()
            try await Task.sleep(for: Constants.Renewal.terminationGrace)
            guard process.isRunning else { return }
            kill(process.processIdentifier, SIGKILL)
        }
        defer { timeoutTask.cancel() }

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(
                    returning: finished.terminationReason == .exit
                        && finished.terminationStatus == EXIT_SUCCESS
                )
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
    }
}
