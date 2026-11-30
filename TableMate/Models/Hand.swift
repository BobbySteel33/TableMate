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

    // Extended Hand History Details (matching user's hand analysis view)
    public var heroPosition: String?
    public var villainPosition: String?
    public var heroCards: String?
    public var headline: String?
    public var potSize: Double?
    public var profitLoss: Double?
    public var effectiveStacks: String?
    public var villainsDetail: String?
    public var preflopAction: String?
    public var flopBoard: String?
    public var flopAction: String?
    public var turnBoard: String?
    public var turnAction: String?
    public var riverBoard: String?
    public var riverAction: String?
    public var handResult: String?
    public var handNotes: String?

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
        createdAt: Date = Date(),
        heroPosition: String? = nil,
        villainPosition: String? = nil,
        heroCards: String? = nil,
        headline: String? = nil,
        potSize: Double? = nil,
        profitLoss: Double? = nil,
        effectiveStacks: String? = nil,
        villainsDetail: String? = nil,
        preflopAction: String? = nil,
        flopBoard: String? = nil,
        flopAction: String? = nil,
        turnBoard: String? = nil,
        turnAction: String? = nil,
        riverBoard: String? = nil,
        riverAction: String? = nil,
        handResult: String? = nil,
        handNotes: String? = nil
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
        self.heroPosition = heroPosition
        self.villainPosition = villainPosition
        self.heroCards = heroCards
        self.headline = headline
        self.potSize = potSize
        self.profitLoss = profitLoss
        self.effectiveStacks = effectiveStacks
        self.villainsDetail = villainsDetail
        self.preflopAction = preflopAction
        self.flopBoard = flopBoard
        self.flopAction = flopAction
        self.turnBoard = turnBoard
        self.turnAction = turnAction
        self.riverBoard = riverBoard
        self.riverAction = riverAction
        self.handResult = handResult
        self.handNotes = handNotes
    }

    // MARK: - Preflop & Stats Inferred Helpers (Self-healing)

    public var effectivePfr: Bool {
        if pfr { return true }
        let checkText = "\(tag) \(headline ?? "") \(preflopAction ?? "")".lowercased()
        let pfrKeywords = [
            "open", "opens", "opened", "opening", "iso", "isolated", "isolates", "isolation",
            "raise", "raises", "raised", "raising", "3-bet", "3bet", "3 bet", "3!", "three-bet",
            "4-bet", "4bet", "4 bet", "4!", "four-bet", "squeeze", "squeezed", "shove pre", "jammed pre", "pfr",
            "hero bet", "hero bets", "bets pre", "bet pre", "preflop bet"
        ]
        for kw in pfrKeywords {
            if checkText.contains(kw) {
                return true
            }
        }
        return false
    }

    public var effectiveVpip: Bool {
        if vpip || effectivePfr { return true }
        let checkText = "\(tag) \(headline ?? "") \(preflopAction ?? "")".lowercased()
        if checkText.contains("check my option") || checkText.contains("checked option") || checkText.contains("free flop") || checkText.contains("walk") || checkText.contains("folded pre") || checkText.contains("fold preflop") {
            return false
        }
        return true
    }

    // MARK: - Display Helpers

    public var displayTitle: String {
        if let headline = headline, !headline.isEmpty {
            var prefix = ""
            if let pos = heroPosition, !pos.isEmpty {
                prefix += pos + " "
            }
            if let cards = heroCards, !cards.isEmpty {
                prefix += cards + " - "
            }
            return prefix + headline
        }
        return tag.isEmpty ? "Hand #\(id.uuidString.prefix(4))" : tag
    }

    public var displaySubtitle: String {
        var components: [String] = []
        if let s = session {
            components.append("\(s.game) - Live Cash (\(s.venue))")
        }
        if let heroPos = heroPosition, let villainPos = villainPosition, !heroPos.isEmpty, !villainPos.isEmpty {
            components.append("\(heroPos) vs \(villainPos)")
        } else if let heroPos = heroPosition, !heroPos.isEmpty {
            components.append("Hero \(heroPos)")
        }
        if let stacks = effectiveStacks, !stacks.isEmpty {
            components.append("Effective stacks \(stacks)")
        }
        return components.joined(separator: " · ")
    }

    public var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d, yyyy"
        return formatter.string(from: createdAt)
    }

    /// Full text export representation matching the poker screenshot format
    public var exportAsText: String {
        var text = ""
        text += "\(displayTitle)\n"
        text += "\(formattedDate)\n"
        if !displaySubtitle.isEmpty {
            text += "\(displaySubtitle)\n"
        }
        text += "----------------------------------------\n"

        if let s = session {
            text += "\(s.game) - Live Cash (\(s.venue))\n"
        }
        let posText = heroPosition ?? "Unknown Position"
        let cardsText = heroCards ?? "Unknown Cards"
        let stackText = effectiveStacks ?? "Stack Unknown"
        text += "\(posText) / \(cardsText) / \(stackText)\n\n"

        if let villains = villainsDetail, !villains.isEmpty {
            text += "VILLAINS:\n\(villains)\n\n"
        }

        if let preflop = preflopAction, !preflop.isEmpty {
            text += "PREFLOP:\n\(preflop)\n\n"
        }

        if let flop = flopAction, !flop.isEmpty {
            text += "FLOP:\n\(flop)\n\n"
        }

        if let turn = turnAction, !turn.isEmpty {
            text += "TURN:\n\(turn)\n\n"
        }

        if let river = riverAction, !river.isEmpty {
            text += "RIVER:\n\(river)\n\n"
        }

        if let pot = potSize {
            text += "Total Pot: $\(Int(pot))\n\n"
        }

        if let result = handResult, !result.isEmpty {
            text += "RESULT:\n\(result)\n\n"
        }

        if let notes = handNotes, !notes.isEmpty {
            text += "NOTES:\n\(notes)\n"
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
