import Foundation

public struct ReminderTimer: Codable, Equatable {
    public enum Countdown: Codable, Equatable {
        case idle, running(deadline: Double), paused(remaining: Double), finished
    }

    public let id: Int
    public var name: String?
    public var minutes: Int
    public internal(set) var countdown = Countdown.idle
    public internal(set) var length: Double = 0
    public var hidden = false
    public var link = ""
    public var completionURL: URL? { countdown == .finished ? Self.webURL(link) : nil }

    public init(id: Int, minutes: Int) {
        self.id = id
        self.minutes = min(999, max(1, minutes))
    }

    public static func webURL(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: { $0.isWhitespace || $0 == "\\" }),
              text.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    mutating func restore(at now: Double) {
        minutes = min(999, max(1, minutes))
        if !(0 ... 999 * 60).contains(length) { reset() }
        switch countdown {
        case .running(let deadline): countdown = .running(deadline: min(deadline, now + length))
        case .paused(let remaining): countdown = .paused(remaining: max(0, min(remaining, length)))
        case .idle, .finished: break
        }
    }

    public func remaining(at now: Double) -> Double {
        switch countdown {
        case .idle: Double(minutes * 60)
        case .running(let deadline): max(0, deadline - now)
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    public mutating func toggle(at now: Double) {
        switch countdown {
        case .idle, .finished:
            length = Double(minutes * 60)
            countdown = .running(deadline: now + length)
        case .running(let deadline):
            if now < deadline { countdown = .paused(remaining: deadline - now) }
        case .paused(let remaining):
            countdown = .running(deadline: now + remaining)
        }
    }

    public mutating func reset() {
        countdown = .idle
        length = 0
    }

    mutating func finishIfDue(at now: Double) {
        guard case .running(let deadline) = countdown, now >= deadline else { return }
        countdown = .finished
        hidden = false
    }
}
