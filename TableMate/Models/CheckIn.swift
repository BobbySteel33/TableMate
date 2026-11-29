import Foundation
import SwiftData

@Model
public final class CheckIn {
    public var id: UUID
    public var sessionId: UUID
    public var number: Int
    public var scheduledAt: Date
    public var answeredAt: Date?
    public var mentalState: String?

    public var session: Session?

    @Relationship(deleteRule: .cascade, inverse: \Hand.checkIn)
    public var hands: [Hand] = []

    public init(
        id: UUID = UUID(),
        sessionId: UUID,
        number: Int,
        scheduledAt: Date,
        answeredAt: Date? = nil,
        mentalState: String? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.number = number
        self.scheduledAt = scheduledAt
        self.answeredAt = answeredAt
        self.mentalState = mentalState
    }

    public var isAnswered: Bool {
        answeredAt != nil
    }

    public var scheduledTimeFormatted: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: scheduledAt)
    }
}
