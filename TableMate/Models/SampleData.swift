import Foundation
import SwiftData

@MainActor
public struct SampleData {
    public static func seed(into context: ModelContext) {
        // Check if data already exists
        let fetchDescriptor = FetchDescriptor<Session>()
        let existingSessions = (try? context.fetch(fetchDescriptor)) ?? []
        guard existingSessions.isEmpty else { return }

        let calendar = Calendar.current
        var baseDateComponents = DateComponents()
        baseDateComponents.year = 2026
        baseDateComponents.month = 11
        baseDateComponents.day = 28
        baseDateComponents.hour = 17
        baseDateComponents.minute = 22
        let session16Date = calendar.date(from: baseDateComponents) ?? Date()

        // 1. Session 16 (The highlight session from mockup)
        let session16 = Session(
            venue: "PBKC",
            game: "$1/$2 NLH",
            buyIn: 200,
            cashOut: 200,
            plannedLengthMinutes: 360,
            checkInIntervalMinutes: 20,
            status: .ended,
            createdAt: session16Date
        )
        // 3 hours 20 minutes duration
        session16.endedAt = session16Date.addingTimeInterval(3 * 3600 + 20 * 60)

        context.insert(session16)

        // Seed check-ins for Session 16 (10 check-ins over 3h 20m)
        let checkInStates = [
            "Focused / Sharp", "Feeling Good", "Patient / Calm", "Focused / Sharp",
            "Feeling Good", "Patient / Calm", "Bored / Restless", "Focused / Sharp",
            "Feeling Good", "Sharp"
        ]

        var checkIns: [CheckIn] = []
        for i in 1...10 {
            let checkInTime = session16Date.addingTimeInterval(Double(i * 20 * 60))
            let checkIn = CheckIn(
                sessionId: session16.id,
                number: i,
                scheduledAt: checkInTime,
                answeredAt: checkInTime.addingTimeInterval(35),
                mentalState: checkInStates[(i - 1) % checkInStates.count]
            )
            checkIn.session = session16
            context.insert(checkIn)
            checkIns.append(checkIn)
        }
        session16.checkIns = checkIns

        // Hands for Session 16:
        // 13 hands total: 8 won (including 4 won preflop), 1 lost, 4 whiffed.
        // VPIP = 13 (100% of these logged hands entered pot), PFR = 8.
        let handDefinitions: [(tag: String, vpip: Bool, pfr: Bool, outcome: HandOutcome, checkInIdx: Int)] = [
            ("Pocket Kings — won preflop", true, true, .wonPreflop, 0),
            ("87s CO — won $67 pot", true, false, .won, 1),
            ("54o bluff", true, true, .whiffed, 2),
            ("A♠ K♦ > Board: A♥ 7♣ 2♦ +$28", true, true, .won, 3),
            ("Q♦ J♦ > Folded to river bet -$15", true, false, .lost, 3),
            ("7♣ 3♠ > No board action", true, false, .whiffed, 4),
            ("AA limp-re-raise UTG", true, true, .wonPreflop, 5),
            ("JTs BTN flopped flush draw", true, false, .whiffed, 6),
            ("99 MP flopped set +$54", true, true, .won, 7),
            ("AKs 4-bet shove", true, true, .wonPreflop, 7),
            ("66 set over set scare", true, false, .won, 8),
            ("AQo HJ won preflop c-bet", true, true, .wonPreflop, 9),
            ("KQs blind vs blind missed river", true, false, .whiffed, 9)
        ]

        var session16Hands: [Hand] = []
        for (idx, h) in handDefinitions.enumerated() {
            let assignedCheckIn = checkIns[min(h.checkInIdx, checkIns.count - 1)]
            let hand = Hand(
                sessionId: session16.id,
                checkInId: assignedCheckIn.id,
                tag: h.tag,
                vpip: h.vpip,
                pfr: h.pfr,
                outcome: h.outcome,
                isSplit: false,
                createdAt: assignedCheckIn.scheduledAt.addingTimeInterval(Double(idx * 10))
            )
            hand.session = session16
            hand.checkIn = assignedCheckIn
            context.insert(hand)
            session16Hands.append(hand)
        }
        session16.hands = session16Hands

        // 2. Previous 10 sessions to create the historical running totals:
        // Target across 11 sessions total: $3,400 in, $4,632 out, net +$1,232, 142 hands.
        // Session 16 has: $200 in, $200 out, net $0, 13 hands.
        // Remaining 10 sessions combined have: $3,200 in, $4,432 out, net +$1,232, 129 hands.
        let historicalStats: [(venue: String, game: String, daysAgo: Int, buyIn: Double, cashOut: Double, hands: Int, vpip: Int, pfr: Int)] = [
            ("PBKC", "$1/$2 NLH", 2, 300, 520, 14, 4, 3),
            ("Seminole Hard Rock", "$1/$2 NLH", 5, 400, 780, 16, 5, 3),
            ("PBKC", "$1/$2 NLH", 8, 300, 180, 12, 3, 2),
            ("Isle Casino", "$1/$2 NLH", 12, 300, 610, 15, 5, 4),
            ("PBKC", "$1/$2 NLH", 15, 200, 0, 11, 3, 2),
            ("Seminole Coconut Creek", "$1/$2 NLH", 18, 400, 890, 17, 6, 4),
            ("PBKC", "$1/$2 NLH", 22, 300, 410, 13, 4, 2),
            ("PBKC", "$1/$2 NLH", 26, 400, 242, 10, 3, 2),
            ("Isle Casino", "$1/$2 NLH", 30, 300, 480, 11, 4, 2),
            ("PBKC", "$1/$2 NLH", 35, 300, 320, 10, 3, 1)
        ]

        for s in historicalStats {
            let sessionDate = session16Date.addingTimeInterval(-Double(s.daysAgo * 86400))
            let session = Session(
                venue: s.venue,
                game: s.game,
                buyIn: s.buyIn,
                cashOut: s.cashOut,
                plannedLengthMinutes: 240,
                checkInIntervalMinutes: 20,
                status: .ended,
                createdAt: sessionDate
            )
            session.endedAt = sessionDate.addingTimeInterval(3.5 * 3600)
            context.insert(session)

            for hIdx in 0..<s.hands {
                let isVpip = hIdx < s.vpip
                let isPfr = hIdx < s.pfr
                let outcome: HandOutcome = (hIdx % 3 == 0) ? .won : ((hIdx % 3 == 1) ? .lost : .whiffed)
                let hand = Hand(
                    sessionId: session.id,
                    tag: "Hand #\(hIdx + 1)",
                    vpip: isVpip,
                    pfr: isPfr,
                    outcome: outcome,
                    createdAt: sessionDate.addingTimeInterval(Double(hIdx * 600))
                )
                hand.session = session
                context.insert(hand)
                session.hands.append(hand)
            }
        }

        try? context.save()
    }
}
