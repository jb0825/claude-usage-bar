import Foundation

enum RefreshReason: String, Sendable {
    case activation
    case wake
    case poll
    case hook
    case scheduled
    case popover
    case manual

    fileprivate var requestsRerunWhileInFlight: Bool {
        switch self {
        case .manual, .popover: false
        case .activation, .wake, .poll, .hook, .scheduled: true
        }
    }

    fileprivate var debounceInterval: TimeInterval {
        self == .hook ? Constants.Refresh.hookInterval : Constants.Refresh.minimumInterval
    }
}

enum RefreshOutcome: Equatable, Sendable {
    case success
    case retryable(retryAfter: TimeInterval?)
    case nonRetryable
    case credentialsExpired
    case credentialsRenewed
    case cancelled

    init(_ result: Result<UsageSnapshot, any Error>) {
        switch result {
        case .success:
            self = .success
        case .failure(is CancellationError):
            self = .cancelled
        case .failure(let error as UsageError):
            self = Self.outcome(for: error)
        case .failure:
            self = .retryable(retryAfter: nil)
        }
    }

    private static func outcome(for error: UsageError) -> RefreshOutcome {
        switch error {
        case .network:
            return .retryable(retryAfter: nil)
        case .httpStatus(let status, let retryAfter)
            where status == Constants.API.rateLimitedStatus
            || Constants.API.serverErrorStatuses.contains(status):
            return .retryable(retryAfter: retryAfter)
        case .credentials(.expired):
            return .credentialsExpired
        case .credentials, .unauthorized, .httpStatus, .invalidResponse:
            return .nonRetryable
        }
    }
}

// 비공식 API에 부담을 주지 않도록 호출 시점 규칙을 한곳에 모은다.
// 시계와 타이머에 의존하지 않아 디바운스와 백오프를 그대로 테스트할 수 있다.
struct RefreshScheduler {
    enum Decision: Equatable {
        case startNow
        case startAt(Date)
        case ignore
    }

    private(set) var isInFlight = false
    private(set) var lastAttemptAt: Date?
    private var backoffUntil: Date?
    private var consecutiveFailures = 0
    private var rerunInterval: TimeInterval?
    private var hasRetriedExpiredCredentials = false

    init(lastAttemptAt: Date? = nil) {
        self.lastAttemptAt = lastAttemptAt
    }

    mutating func request(_ reason: RefreshReason, now: Date) -> Decision {
        if isInFlight {
            if reason.requestsRerunWhileInFlight {
                // 여러 트리거가 겹치면 가장 빨리 조회해야 하는 쪽에 맞춘다.
                rerunInterval = min(rerunInterval ?? .infinity, reason.debounceInterval)
            }
            return .ignore
        }

        guard let earliest = earliestStart(for: reason), earliest > now else {
            return .startNow
        }
        // 팝오버는 최근 값이 있으면 그대로 보여주면 되므로 나중으로 예약하지 않는다.
        return reason == .popover ? .ignore : .startAt(earliest)
    }

    mutating func didStart(at date: Date) {
        isInFlight = true
        rerunInterval = nil
        lastAttemptAt = date
    }

    /// 완료 후 자동으로 한 번 더 실행해야 하면 그 시각을 돌려준다.
    mutating func didFinish(_ outcome: RefreshOutcome, at date: Date) -> Date? {
        isInFlight = false
        // 키체인 허용 대기처럼 요청이 늦게 나갈 수 있어 완료 시각부터 최소 간격을 센다.
        lastAttemptAt = date
        var followUpInterval = rerunInterval
        rerunInterval = nil

        if outcome != .credentialsExpired, outcome != .cancelled {
            hasRetriedExpiredCredentials = false
        }

        switch outcome {
        case .success, .nonRetryable:
            consecutiveFailures = 0
            backoffUntil = nil
        case .credentialsExpired:
            // 자동 갱신을 못 했거나 실패한 경우다. 요청 없이 키체인만 다시 읽는 재시도를 딱 한 번 예약해
            // 갱신 신호가 토큰 갱신보다 먼저 도착한 경우를 따라잡고, 이후에는 다음 트리거를 기다린다.
            consecutiveFailures = 0
            backoffUntil = nil
            if !hasRetriedExpiredCredentials {
                hasRetriedExpiredCredentials = true
                followUpInterval = Constants.Refresh.minimumInterval
            }
        case .credentialsRenewed:
            // 갱신 명령도 사용량을 조회하므로 바로 이어서 호출하지 않고 최소 간격 뒤에 조회한다.
            // 그때도 만료 상태면 같은 재시도를 반복하지 않도록 재시도 기회를 쓴 것으로 본다.
            consecutiveFailures = 0
            backoffUntil = nil
            hasRetriedExpiredCredentials = true
            followUpInterval = Constants.Refresh.minimumInterval
        case .retryable(let retryAfter):
            consecutiveFailures += 1
            // 실제 429 응답이 Retry-After: 0을 보냈다. 그 값만 따르면 간격이 늘지 않으므로 더 긴 쪽을 쓴다.
            let backoff = Self.backoffDelay(failures: consecutiveFailures)
            backoffUntil = date.addingTimeInterval(max(retryAfter ?? 0, backoff))
            followUpInterval = Constants.Refresh.minimumInterval
        case .cancelled:
            break
        }

        return followUpInterval.flatMap { debouncedStart(interval: $0) }
    }

    mutating func cancelInFlight() {
        isInFlight = false
        rerunInterval = nil
    }

    static func backoffDelay(failures: Int) -> TimeInterval {
        let multiplier = pow(2, Double(max(failures - 1, 0)))
        return min(Constants.Refresh.backoffBase * multiplier, Constants.Refresh.backoffMaximum)
    }

    private func earliestStart(for reason: RefreshReason) -> Date? {
        switch reason {
        case .manual:
            return nil
        case .wake:
            return backoffUntil
        case .activation, .poll, .hook, .scheduled, .popover:
            return debouncedStart(interval: reason.debounceInterval)
        }
    }

    private func debouncedStart(interval: TimeInterval) -> Date? {
        let debounceEnd = lastAttemptAt?.addingTimeInterval(interval)
        return [debounceEnd, backoffUntil].compactMap { $0 }.max()
    }
}

@MainActor
protocol DelayScheduling {
    /// 반환된 객체를 해제하면 예약이 취소된다.
    func schedule(after delay: TimeInterval, action: @escaping @MainActor () -> Void) -> AnyObject
}

struct DispatchDelayScheduler: DelayScheduling {
    func schedule(after delay: TimeInterval, action: @escaping @MainActor () -> Void) -> AnyObject {
        DispatchDelay(delay: delay, action: action)
    }
}

private final class DispatchDelay {
    private let source: DispatchSourceTimer

    init(delay: TimeInterval, action: @escaping @MainActor () -> Void) {
        source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + delay,
            repeating: .never,
            leeway: .seconds(Int(AppCoordinator.pollLeeway(for: delay)))
        )
        source.setEventHandler {
            Task { @MainActor in
                action()
            }
        }
        source.resume()
    }

    deinit {
        source.cancel()
    }
}
