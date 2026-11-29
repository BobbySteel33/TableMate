import SwiftUI

public enum AppTheme: String, CaseIterable, Identifiable, Codable {
    case pokerFelt = "pokerFelt"
    case iMessage = "iMessage"
    case appleNotes = "appleNotes"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pokerFelt: return "Poker Felt"
        case .iMessage: return "Stealth: Messages"
        case .appleNotes: return "Stealth: Notes"
        }
    }

    public var icon: String {
        switch self {
        case .pokerFelt: return "suit.club.fill"
        case .iMessage: return "message.fill"
        case .appleNotes: return "note.text"
        }
    }

    public var subtitle: String {
        switch self {
        case .pokerFelt: return "Casino dark green felt with chips & stats"
        case .iMessage: return "Looks like an iOS text conversation"
        case .appleNotes: return "Looks like an Apple Notes document"
        }
    }
}

public struct PokerTheme {
    // Dark Poker Table Felt Palette
    public static let backgroundDark = Color(red: 10/255, green: 15/255, blue: 13/255) // #0A0F0D
    public static let feltGreenDeep = Color(red: 13/255, green: 25/255, blue: 18/255) // #0D1912
    public static let cardBackground = Color(red: 18/255, green: 28/255, blue: 22/255) // #121C16
    public static let cardBorder = Color(red: 30/255, green: 47/255, blue: 37/255) // #1E2F25
    public static let subCardBackground = Color(red: 25/255, green: 38/255, blue: 30/255)

    // Accents
    public static let primaryGreen = Color(red: 34/255, green: 197/255, blue: 94/255) // #22C55E
    public static let brightGreen = Color(red: 22/255, green: 163/255, blue: 74/255) // #16A34A
    public static let winGold = Color(red: 234/255, green: 179/255, blue: 8/255) // #EAB308
    public static let lossRed = Color(red: 239/255, green: 68/255, blue: 68/255) // #EF4444
    public static let whiffedGrey = Color(red: 107/255, green: 114/255, blue: 128/255) // #6B7280
    public static let wonPreflopTeal = Color(red: 13/255, green: 148/255, blue: 136/255) // #0D9488

    // Stealth iMessage Palette
    public static let iMessageBlue = Color(red: 0/255, green: 122/255, blue: 255/255)
    public static let iMessageIncoming = Color(red: 38/255, green: 38/255, blue: 40/255)
    public static let iMessageBackground = Color.black

    // Stealth Notes Palette
    public static let notesYellow = Color(red: 234/255, green: 179/255, blue: 8/255)
    public static let notesBackground = Color(red: 24/255, green: 24/255, blue: 26/255)
    public static let notesCardBackground = Color(red: 34/255, green: 34/255, blue: 36/255)

    // Text colors
    public static let textPrimary = Color.white
    public static let textSecondary = Color(red: 156/255, green: 163/255, blue: 175/255)
    public static let textMuted = Color(red: 107/255, green: 114/255, blue: 128/255)

    // Gradients
    public static let feltGradient = LinearGradient(
        colors: [
            Color(red: 16/255, green: 32/255, blue: 23/255),
            Color(red: 9/255, green: 16/255, blue: 12/255)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

public struct PokerCardModifier: ViewModifier {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 16

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(PokerTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
            )
    }
}

extension View {
    public func pokerCard(padding: CGFloat = 16, cornerRadius: CGFloat = 16) -> some View {
        self.modifier(PokerCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}
