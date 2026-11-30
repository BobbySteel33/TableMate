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
        // Hands for Session 16 (Populated with rich details matching the screenshot format):
        struct SampleHandDef {
            let heroPos: String
            let cards: String
            let headline: String
            let villainPos: String
            let stack: String
            let pot: Double
            let pl: Double
            let outcome: HandOutcome
            let vpip: Bool
            let pfr: Bool
            let villains: String
            let preflop: String
            let flop: String
            let turn: String
            let river: String
            let result: String
            let notes: String
            let checkInIdx: Int
        }

        let richHands: [SampleHandDef] = [
            SampleHandDef(
                heroPos: "BB",
                cards: "5♣ 4♦",
                headline: "Check-raise on the turn takes the $74 pot",
                villainPos: "UTG",
                stack: "Stack Unknown",
                pot: 74,
                pl: 74,
                outcome: .won,
                vpip: true,
                pfr: false,
                villains: "UTG – Stack Unknown (raised $7 preflop, bet $10 on the flop, bet $15 on the turn, folded to the $75 check-raise); BTN – Stack Unknown (called $7 preflop, called $10 on the flop, folded on the turn); CO – Stack Unknown (called $7 preflop)",
                preflop: "UTG raises to $7 / CO calls $7 / BTN calls $7 / Hero (BB) calls $7 (4 players)",
                flop: "Flop ($29) – Q♦ 6♠ 7♣\nUTG bets $10 / BTN calls $10 / Hero calls $10 (3 players)",
                turn: "Turn ($59) – K♦\nUTG bets $15 / BTN folds / Hero check-raises to $75 / UTG folds (1 player)",
                river: "River – Not reached (hand ends on the turn)",
                result: "Hero check-raises the under-the-gun player's $15 turn bet to $75 and takes it down. Profit not stated in the filed record.",
                notes: "Hero wins the $74 pot with a turn check-raise; UTG folds",
                checkInIdx: 1
            ),
            SampleHandDef(
                heroPos: "CO",
                cards: "8♠ 7♠",
                headline: "Double barrel wins the $67 pot",
                villainPos: "Limper",
                stack: "$200",
                pot: 67,
                pl: 67,
                outcome: .won,
                vpip: true,
                pfr: true,
                villains: "Limper (called $2 preflop, called $10 flop c-bet, folded turn)",
                preflop: "Limper limps $2 / Hero (CO) raises to $8 / Blinds fold / Limper calls",
                flop: "Flop ($19) – A♠ 9♦ 6♠\nLimper checks / Hero bets $12 / Limper calls",
                turn: "Turn ($43) – 5♣\nLimper checks / Hero bets $24 / Limper folds",
                river: "River – Not reached",
                result: "Hero double barrels the turn straight completion and takes down $67 pot.",
                notes: "Turn barrel very effective against wide limping range.",
                checkInIdx: 2
            ),
            SampleHandDef(
                heroPos: "BB",
                cards: "A♦ 2♦",
                headline: "Nut flush loses to rivered kings full, -$135",
                villainPos: "CO",
                stack: "CO: $200 effective; UTG: $35",
                pot: 270,
                pl: -135,
                outcome: .lost,
                vpip: true,
                pfr: false,
                villains: "CO – Stack $200 (raised $7 preflop, called turn raise, jammed river)",
                preflop: "CO raises to $7 / Hero (BB) calls $7 with A♦ 2♦",
                flop: "Flop ($17) – K♦ 8♦ 4♦\nHero checks / CO bets $10 / Hero calls $10",
                turn: "Turn ($37) – 3♠\nHero bets $25 / CO calls $25",
                river: "River ($87) – K♠\nHero bets $45 / CO raises all-in $158 / Hero calls $93",
                result: "CO shows K♥ K♣ for rivered full house. Hero loses $135.",
                notes: "Tough cooler on paired board. Villain had slowplayed top set.",
                checkInIdx: 3
            ),
            SampleHandDef(
                heroPos: "BB",
                cards: "T-T",
                headline: "Rivered set of tens takes the $129 pot, +$77",
                villainPos: "BTN",
                stack: "Stack Unknown",
                pot: 129,
                pl: 77,
                outcome: .won,
                vpip: true,
                pfr: true,
                villains: "BTN – Stack Unknown (opened $6 on button, called 3-bet, paid off river)",
                preflop: "BTN raises $6 / Hero (BB) 3-bets to $22 / BTN calls",
                flop: "Flop ($45) – Q♠ 8♦ 2♣\nHero c-bets $15 / BTN calls",
                turn: "Turn ($75) – 4♥\nHero checks / BTN checks",
                river: "River ($75) – T♠\nHero bets $38 / BTN calls $38",
                result: "Hero rivers set of tens and extracts river value from Qx.",
                notes: "Checking the turn induced river bluff/call.",
                checkInIdx: 4
            ),
            SampleHandDef(
                heroPos: "CO",
                cards: "6♦ 4♦",
                headline: "Two pair holds, villain folds to the turn jam, +$47",
                villainPos: "EP",
                stack: "EP: $85 after flop raise",
                pot: 94,
                pl: 47,
                outcome: .won,
                vpip: true,
                pfr: false,
                villains: "EP – Villain Early Position: $85 left after calling flop raise",
                preflop: "EP raises to $6 / Hero (CO) calls $6",
                flop: "Flop ($15) – 6♠ 4♣ 9♥\nEP bets $10 / Hero raises to $28 / EP calls",
                turn: "Turn ($71) – 2♠\nEP checks / Hero jams $57 / EP folds",
                river: "River – Not reached",
                result: "Two pair holds, villain folds to the turn jam.",
                notes: "Aggressive flop raise capitalized on capped EP range.",
                checkInIdx: 5
            ),
            SampleHandDef(
                heroPos: "CO",
                cards: "K♥ Q♥",
                headline: "Top pair holds on a flushing river, +$142",
                villainPos: "BB",
                stack: "BB: $200",
                pot: 182,
                pl: 142,
                outcome: .won,
                vpip: true,
                pfr: true,
                villains: "BB – Called 2 barrels, checked river",
                preflop: "Hero (CO) raises $8 / BB calls",
                flop: "Flop ($17) – K♠ 7♦ 3♣\nBB checks / Hero bets $10 / BB calls",
                turn: "Turn ($37) – 8♥\nBB checks / Hero bets $25 / BB calls",
                river: "River ($87) – 2♥\nBB checks / Hero checks back",
                result: "Hero shows K♥ Q♥, BB mucks. Hero takes down pot.",
                notes: "Sensible check back on river to prevent check-raise.",
                checkInIdx: 6
            ),
            SampleHandDef(
                heroPos: "BB",
                cards: "A♠ K♦",
                headline: "Ace-king jams turn and holds, +$256",
                villainPos: "SB",
                stack: "SB: $240",
                pot: 320,
                pl: 256,
                outcome: .won,
                vpip: true,
                pfr: true,
                villains: "SB – Blind vs blind aggression, called turn shove with draw",
                preflop: "SB raises to $9 / Hero (BB) 3-bets to $28 / SB calls",
                flop: "Flop ($56) – A♦ T♣ 4♠\nSB checks / Hero bets $25 / SB raises to $75 / Hero calls",
                turn: "Turn ($206) – 7♦\nSB bets $60 / Hero jams $145 / SB calls",
                river: "River ($320) – 2♣\nHero shows A♠ K♦ and wins.",
                result: "Ace-king holds against SB combo draw.",
                notes: "Huge pot in blind vs blind battle.",
                checkInIdx: 7
            )
        ]

        var session16Hands: [Hand] = []
        for (idx, h) in richHands.enumerated() {
            let assignedCheckIn = checkIns[min(h.checkInIdx, checkIns.count - 1)]
            let hand = Hand(
                sessionId: session16.id,
                checkInId: assignedCheckIn.id,
                tag: "\(h.heroPos) \(h.cards) - \(h.headline)",
                vpip: h.vpip,
                pfr: h.pfr,
                outcome: h.outcome,
                isSplit: false,
                createdAt: assignedCheckIn.scheduledAt.addingTimeInterval(Double(idx * 15)),
                heroPosition: h.heroPos,
                villainPosition: h.villainPos,
                heroCards: h.cards,
                headline: h.headline,
                potSize: h.pot,
                profitLoss: h.pl,
                effectiveStacks: h.stack,
                villainsDetail: h.villains,
                preflopAction: h.preflop,
                flopAction: h.flop,
                turnAction: h.turn,
                riverAction: h.river,
                handResult: h.result,
                handNotes: h.notes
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
