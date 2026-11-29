import SwiftUI

public struct ChipIconView: View {
    public var size: CGFloat = 28
    public var monogram: String = "TM"
    public var chipColor: Color = PokerTheme.brightGreen

    public var body: some View {
        ZStack {
            // Outer chip edge
            Circle()
                .fill(chipColor)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.4), radius: 2, x: 0, y: 1)

            // Dashed ring (poker chip inserts)
            Circle()
                .strokeBorder(
                    Color.white.opacity(0.85),
                    style: StrokeStyle(lineWidth: size * 0.09, dash: [size * 0.16, size * 0.14])
                )
                .frame(width: size * 0.82, height: size * 0.82)

            // Inner chip core
            Circle()
                .fill(Color(red: 10/255, green: 22/255, blue: 15/255))
                .frame(width: size * 0.58, height: size * 0.58)

            // Monogram text or star
            if !monogram.isEmpty {
                Text(monogram)
                    .font(.system(size: size * 0.28, weight: .black, design: .serif))
                    .foregroundColor(PokerTheme.winGold)
            }
        }
    }
}

public struct CardSuitIcon: View {
    public var suit: String // "♠", "♥", "♦", "♣"
    public var size: CGFloat = 14

    public var body: some View {
        let isRed = (suit == "♥" || suit == "♦")
        Text(suit)
            .font(.system(size: size, weight: .bold))
            .foregroundColor(isRed ? PokerTheme.lossRed : Color.white)
    }
}
