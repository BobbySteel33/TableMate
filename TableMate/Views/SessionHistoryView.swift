import SwiftUI
import SwiftData

public struct SessionHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]

    @State private var selectedSession: Session?

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Session History")
                                .font(.system(size: 26, weight: .bold, design: .serif))
                                .foregroundColor(PokerTheme.textPrimary)
                            Spacer()
                            Text("\(sessions.count) total")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(PokerTheme.textSecondary)
                        }
                        .padding(.vertical, 8)

                        ForEach(sessions) { session in
                            Button(action: {
                                selectedSession = session
                            }) {
                                VStack(spacing: 12) {
                                    HStack {
                                        ChipIconView(size: 28, monogram: String(session.venue.prefix(2)).uppercased())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(session.venue) • \(session.game)")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundColor(PokerTheme.textPrimary)
                                            Text("\(session.dateFormatted) • \(session.timeRangeFormatted)")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundColor(PokerTheme.textSecondary)
                                        }

                                        Spacer()

                                        let net = session.net
                                        Text(net >= 0 ? "+$\(Int(net))" : "-$\(Int(abs(net)))")
                                            .font(.system(size: 18, weight: .heavy))
                                            .foregroundColor(net > 0 ? PokerTheme.primaryGreen : (net < 0 ? PokerTheme.lossRed : PokerTheme.textSecondary))
                                    }

                                    Divider().background(PokerTheme.cardBorder)

                                    HStack {
                                        Text("\(session.handsCount) hands • \(session.elapsedFormatted)")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(PokerTheme.textSecondary)
                                        Spacer()
                                        Text("VPIP \(String(format: "%.1f%%", session.vpipPercentage)) • PFR \(String(format: "%.1f%%", session.pfrPercentage))")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(PokerTheme.winGold)
                                    }
                                }
                                .pokerCard(padding: 14, cornerRadius: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.textSecondary)
                }
            }
            .sheet(item: $selectedSession) { session in
                NavigationStack {
                    SessionSummaryView(session: session, isReviewMode: true)
                }
            }
        }
    }
}
