import Foundation
import SwiftData

public enum HandOutcome: String, Codable, CaseIterable {
    case won = "won"
    case lost = "lost"
    case whiffed = "whiffed"
    case wonPreflop = "wonPreflop"

    public var title: String {
        switch self {
        case .won: return "Won"
        case .lost: return "Lost"
        case .whiffed: return "Whiffed"
        case .wonPreflop: return "Won preflop"
        }
    }
}

@Model
public final class Hand {
    public var id: UUID
    public var sessionId: UUID
    public var checkInId: UUID?
    public var tag: String
    public var vpip: Bool
    public var pfr: Bool
    public var outcomeRaw: String?
    public var isSplit: Bool
    public var createdAt: Date

    public var session: Session?
    public var checkIn: CheckIn?

    public var outcome: HandOutcome? {
        get {
            guard let raw = outcomeRaw else { return nil }
            return HandOutcome(rawValue: raw)
        }
        set {
            outcomeRaw = newValue?.rawValue
        }
    }

    public init(
        id: UUID = UUID(),
        sessionId: UUID,
        checkInId: UUID? = nil,
        tag: String = "",
        vpip: Bool = true,
        pfr: Bool = false,
        outcome: HandOutcome? = nil,
        isSplit: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sessionId = sessionId
        self.checkInId = checkInId
        self.tag = tag
        self.vpip = vpip
        self.pfr = pfr
        self.outcomeRaw = outcome?.rawValue
        self.isSplit = isSplit
        self.createdAt = createdAt
    }
}
