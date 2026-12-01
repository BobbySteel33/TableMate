import Foundation
import SwiftData

public enum SessionStatus: String, Codable, CaseIterable {
    case active = "active"
    case paused = "paused"
    case ended = "ended"
}

@Model
public final class Session {
    public var id: UUID
    public var date: Date
    public var venue: String
    public var game: String
    public var buyIn: Double
    public var cashOut: Double?
    public var plannedLengthMinutes: Int
    public var checkInIntervalMinutes: Int
    public var statusRaw: String
    public var createdAt: Date
    public var pausedAt: Date?
    public var totalPausedSeconds: TimeInterval
    public var endedAt: Date?
    public var handsPerHour: Double?
    public var manualHandsDealt: Int?

    @Relationship(deleteRule: .cascade, inverse: \CheckIn.session)
    public var checkIns: [CheckIn] = []

    @Relationship(deleteRule: .cascade, inverse: \Hand.session)
    public var hands: [Hand] = []

    public var status: SessionStatus {
        get { SessionStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        venue: String,
        game: String,
        buyIn: Double,
        cashOut: Double? = nil,
        plannedLengthMinutes: Int = 360,
        checkInIntervalMinutes: Int = 20,
        status: SessionStatus = .active,
        createdAt: Date = Date(),
        handsPerHour: Double? = nil,
        manualHandsDealt: Int? = nil
    ) {
        self.id = id
        self.date = date
        self.venue = venue
        self.game = game
        self.buyIn = buyIn
        self.cashOut = cashOut
        self.plannedLengthMinutes = plannedLengthMinutes
        self.checkInIntervalMinutes = checkInIntervalMinutes
        self.statusRaw = status.rawValue
        self.createdAt = createdAt
        self.pausedAt = nil
        self.totalPausedSeconds = 0
        self.endedAt = nil
        self.handsPerHour = handsPerHour
        self.manualHandsDealt = manualHandsDealt
    }

    // MARK: - Derived Metrics Per Session

    public var handsCount: Int {
        hands.count
    }

    public var effectiveHandsPerHour: Double {
        if let hph = handsPerHour, hph > 0 {
            return hph
        }
        let saved = UserDefaults.standard.double(forKey: "poker_hands_per_hour_default")
        return saved > 0 ? saved : 30.0
    }

    /// Total hands dealt to the player during the session (estimated from hands/hr or manually specified)
    public var totalHandsDealt: Int {
        if let manual = manualHandsDealt, manual > 0 {
            return max(handsCount, manual)
        }
        let hours = elapsedSeconds / 3600.0
        let calculated = Int(round(hours * effectiveHandsPerHour))
        return max(max(handsCount, 1), calculated)
    }

    public var vpipCount: Int {
        hands.filter { $0.effectiveVpip }.count
    }

    /// VPIP calculated against actual hands dealt to the player in live poker
    public var vpipPercentage: Double {
        let dealt = totalHandsDealt
        guard dealt > 0 else { return 0.0 }
        return min(100.0, (Double(vpipCount) / Double(dealt)) * 100.0)
    }

    public var pfrCount: Int {
        hands.filter { $0.effectivePfr }.count
    }

    /// PFR calculated against actual hands dealt to the player in live poker
    public var pfrPercentage: Double {
        let dealt = totalHandsDealt
        guard dealt > 0 else { return 0.0 }
        return min(100.0, (Double(pfrCount) / Double(dealt)) * 100.0)
    }

    public var wonCount: Int {
        hands.filter { $0.outcomeRaw == HandOutcome.won.rawValue || $0.outcomeRaw == HandOutcome.wonPreflop.rawValue }.count
    }

    public var lostCount: Int {
        hands.filter { $0.outcomeRaw == HandOutcome.lost.rawValue }.count
    }

    public var whiffedCount: Int {
        hands.filter { $0.outcomeRaw == HandOutcome.whiffed.rawValue }.count
    }

    public var wonPreflopCount: Int {
        hands.filter { $0.outcomeRaw == HandOutcome.wonPreflop.rawValue }.count
    }

    public var net: Double {
        guard let cashOut = cashOut else { return 0.0 }
        return cashOut - buyIn
    }

    /// Elapsed time in seconds calculated from wall-clock time
    public var elapsedSeconds: TimeInterval {
        let referenceEnd = endedAt ?? Date()
        var elapsed = referenceEnd.timeIntervalSince(createdAt) - totalPausedSeconds
        if status == .paused, let pausedAt = pausedAt {
            elapsed -= Date().timeIntervalSince(pausedAt)
        }
        return max(0, elapsed)
    }

    public var elapsedFormatted: String {
        let totalSeconds = Int(elapsedSeconds)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    public var startTimeFormatted: String {
        createdAt.formatted(date: .omitted, time: .shortened)
    }

    public var endTimeFormatted: String? {
        endedAt?.formatted(date: .omitted, time: .shortened)
    }

    public var timeRangeFormatted: String {
        if let end = endTimeFormatted {
            return "\(startTimeFormatted) – \(end)"
        } else {
            return "Started \(startTimeFormatted)"
        }
    }

    /// Estimated hands dealt based on ~30 hands per hour live low-stakes pace
    public var handsDealtEstimate: Int {
        let hours = elapsedSeconds / 3600.0
        return max(handsCount, Int(round(hours * 30.0)))
    }

    public var totalCheckInsPlanned: Int {
        guard checkInIntervalMinutes > 0 else { return 18 }
        return plannedLengthMinutes / checkInIntervalMinutes
    }

    public var completedCheckInsCount: Int {
        checkIns.filter { $0.answeredAt != nil }.count
    }
}
