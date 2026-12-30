import Foundation

enum Constants {
    enum API {
        static let usageEndpoint = "https://api.anthropic.com/api/oauth/usage"
        static let betaHeaderName = "anthropic-beta"
        // 헤더 없이도 응답했지만(1단계 실측), Claude Code와 같은 요청 형식을 유지한다.
        static let betaHeaderValue = "oauth-2025-04-20"
        static let requestTimeout: TimeInterval = 15
        static let rateLimitedStatus = 429
        static let serverErrorStatuses = 500..<600
        static let retryAfterHeaderName = "Retry-After"
        static let httpDateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        static let httpDateLocaleIdentifier = "en_US_POSIX"
    }

    enum Hook {
        static let notificationName = "com.claudeusagebar.refresh"
    }

    enum Refresh {
        static let minimumInterval: TimeInterval = 60
        // 대화 중에는 hook이 계속 오므로 최소 간격마다 조회하면 429를 받을 수 있다.
        static let hookInterval: TimeInterval = 120
        // 잠깐의 429나 네트워크 끊김은 재시도로 해결되므로 오래 지연됐을 때만 알린다.
        static let staleThreshold: TimeInterval = 600
        static let backoffBase: TimeInterval = 60
        static let backoffMaximum: TimeInterval = 900
    }

    enum ClaudeApp {
        static let bundleIdentifiers: Set<String> = ["com.anthropic.claudefordesktop"]
    }

    enum Keychain {
        static let service = "Claude Code-credentials"
    }

    enum Renewal {
        // GUI 앱은 셸의 PATH를 물려받지 않아 Claude Code의 설치 위치를 직접 확인한다.
        static let executablePaths = [
            "~/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        static let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        // safe-mode가 없으면 사용자의 hook이 실행돼 이 앱으로 갱신 신호가 되돌아온다(실측).
        static let arguments = ["-p", "/usage", "--safe-mode", "--no-session-persistence"]
        static let timeout: Duration = .seconds(60)
        static let terminationGrace: Duration = .seconds(5)
        static let minimumInterval: TimeInterval = 1800
    }

    enum Polling {
        static let defaultInterval: TimeInterval = 300
        static let minimumLeeway: TimeInterval = 30
        static let leewayRatio = 0.1
        static let intervalKey = "pollInterval"
        static let intervalRange: ClosedRange<TimeInterval> = 60...900
        static let intervalOptions: [TimeInterval] = [60, 300, 600, 900]
    }

    enum Usage {
        static let maximumPercent = 100.0
        static let warningThreshold = 80
        static let criticalThreshold = 95
    }

    enum Time {
        static let secondsPerMilli = 0.001
        static let secondsPerMinute = 60.0
    }

    enum DateFormat {
        static let localeIdentifier = "ko_KR"
        static let time = "HH:mm"
        static let monthDayWeekdayTime = "M월 d일 (E) HH:mm"
        static let spokenHour = "a h시"
        static let spokenHourMinute = "a h시 m분"
        static let spokenMonthDayWeekday = "M월 d일 EEEE"
    }

    enum Popover {
        static let width = 300.0
        static let horizontalInset = 14.0
        static let titleTopPadding = 12.0
        static let titleBottomPadding = 8.0
        static let sectionVerticalPadding = 10.0
        static let rowSpacing = 6.0
        static let bannerSpacing = 6.0
        static let menuInset = 6.0
        static let menuRowHorizontalPadding = 8.0
        static let menuRowVerticalPadding = 3.0
        static let reopenGuardInterval: TimeInterval = 0.3
    }

    enum StatusItem {
        static let autosaveName = "ClaudeUsageBarStatusItem"
        static let fontSize = 12.0
    }

    enum Cache {
        static let usageStateKey = "usageState.v1"
    }

    enum Logging {
        static let subsystem = "com.claudeusagebar"
    }

    enum Environment {
        static let xcTestConfiguration = "XCTestConfigurationFilePath"
    }
}
