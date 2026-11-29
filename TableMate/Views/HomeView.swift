import SwiftUI
import SwiftData

public struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]

    @State private var showingNewSessionSheet = false
    @State private var activeLiveSession: Session?
    @State private var selectedHistoricalSession: Session?
    @State private var showingSettingsAlert = false
    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue

    private var currentTheme: AppTheme {
        get { AppTheme(rawValue: currentThemeRaw) ?? .pokerFelt }
        set { currentThemeRaw = newValue.rawValue }
    }

    @ObservedObject private var notificationManager = NotificationManager.shared

    // Aggregate derived metrics across all sessions
    private var totalIn: Double {
        sessions.reduce(0) { $0 + $1.buyIn }
    }

    private var totalOut: Double {
        sessions.reduce(0) { $0 + ($1.cashOut ?? 0) }
    }

    private var netTotal: Double {
        totalOut - totalIn
    }

    private var totalHands: Int {
        sessions.reduce(0) { $0 + $1.handsCount }
    }

    private var totalVpipHands: Int {
        sessions.reduce(0) { $0 + $1.vpipCount }
    }

    private var overallVpipPercentage: Double {
        guard totalHands > 0 else { return 0.0 }
        return (Double(totalVpipHands) / Double(totalHands)) * 100.0
    }

    private var totalPfrHands: Int {
        sessions.reduce(0) { $0 + $1.pfrCount }
    }

    private var overallPfrPercentage: Double {
        guard totalHands > 0 else { return 0.0 }
        return (Double(totalPfrHands) / Double(totalHands)) * 100.0
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // App Branding Header
                        headerView

                        // Active Session Banner if one is currently in progress
                        if let live = sessions.first(where: { $0.status == .active || $0.status == .paused }) {
                            activeSessionBanner(session: live)
                        }

                        // Running Totals Overview Card
                        runningTotalsCard

                        // Start New Session Button
                        newSessionButton

                        // Recent / Past Sessions Section
                        sessionsListSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingNewSessionSheet) {
                NewSessionView { startedSession in
                    self.activeLiveSession = startedSession
                }
            }
            .fullScreenCover(item: $activeLiveSession) { session in
                LiveSessionView(session: session)
            }
            .sheet(item: $selectedHistoricalSession) { session in
                NavigationStack {
                    SessionSummaryView(session: session, isReviewMode: true)
                }
            }
            .onAppear {
                // Check if there is an existing active session to restore
                if let live = sessions.first(where: { $0.status == .active || $0.status == .paused }) {
                    if activeLiveSession == nil {
                        activeLiveSession = live
                    }
                }
                // Seed initial preview data if first launch
                SampleData.seed(into: modelContext)
            }
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack(spacing: 12) {
            ChipIconView(size: 38, monogram: "TM")
            VStack(alignment: .leading, spacing: 2) {
                Text("Table Mate")
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundColor(PokerTheme.textPrimary)
                Text("Live Poker Session Tracker")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textSecondary)
            }
            Spacer()

            Menu {
                Section("Display Theme") {
                    ForEach(AppTheme.allCases) { theme in
                        Button(action: {
                            currentThemeRaw = theme.rawValue
                        }) {
                            HStack {
                                Label(theme.title, systemImage: theme.icon)
                                if currentTheme == theme {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: currentTheme.icon)
                        .font(.system(size: 13, weight: .semibold))
                    Text(currentTheme.title)
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(currentTheme == .pokerFelt ? PokerTheme.primaryGreen : (currentTheme == .iMessage ? PokerTheme.iMessageBlue : PokerTheme.notesYellow))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(PokerTheme.cardBorder, lineWidth: 1)
                )
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Active Session Quick Resume Banner
    private func activeSessionBanner(session: Session) -> some View {
        Button(action: {
            activeLiveSession = session
        }) {
            HStack(spacing: 14) {
                Circle()
                    .fill(session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold)
                    .frame(width: 12, height: 12)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.8), lineWidth: 2)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.status == .active ? "LIVE SESSION IN PROGRESS" : "SESSION PAUSED (BREAK)")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold)
                    Text("\(session.venue) • \(session.game) • \(session.elapsedFormatted)")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                }

                Spacer()

                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(PokerTheme.primaryGreen)
            }
            .pokerCard(padding: 14, cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Running Totals Card
    private var runningTotalsCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Running Totals")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                Spacer()
                Text("\(sessions.count) Sessions • \(totalHands) Hands")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(PokerTheme.textSecondary)
            }

            // In / Out row
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TOTAL IN")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(totalIn))")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)

                VStack(alignment: .leading, spacing: 4) {
                    Text("TOTAL OUT")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(totalOut))")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)
            }

            // Net Profit & Hands Row
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NET PROFIT")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)

                    HStack(spacing: 4) {
                        Text(netTotal >= 0 ? "+$\(Int(netTotal))" : "-$\(Int(abs(netTotal)))")
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundColor(netTotal > 0 ? PokerTheme.primaryGreen : (netTotal < 0 ? PokerTheme.lossRed : PokerTheme.textSecondary))
                        if netTotal > 0 {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(PokerTheme.primaryGreen)
                        } else if netTotal < 0 {
                            Image(systemName: "arrow.down.right")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(PokerTheme.lossRed)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)

                VStack(alignment: .leading, spacing: 4) {
                    Text("OVERALL VPIP / PFR")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text(String(format: "%.1f%% / %.1f%%", overallVpipPercentage, overallPfrPercentage))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(PokerTheme.winGold)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 18)
    }

    // MARK: - New Session Button
    private var newSessionButton: some View {
        Button(action: {
            showingNewSessionSheet = true
        }) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                Text("START NEW SESSION")
                    .font(.system(size: 16, weight: .heavy))
                    .tracking(0.5)
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(PokerTheme.primaryGreen)
            .cornerRadius(16)
            .shadow(color: PokerTheme.primaryGreen.opacity(0.3), radius: 8, x: 0, y: 4)
        }
    }

    // MARK: - Sessions List Section
    private var sessionsListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Past Sessions")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(PokerTheme.textPrimary)

            if sessions.isEmpty {
                VStack(spacing: 10) {
                    Text("No sessions recorded yet")
                        .font(.system(size: 15))
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("Tap 'Start New Session' when sitting down at the table.")
                        .font(.system(size: 13))
                        .foregroundColor(PokerTheme.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .pokerCard()
            } else {
                ForEach(sessions) { session in
                    Button(action: {
                        if session.status == .active || session.status == .paused {
                            activeLiveSession = session
                        } else {
                            selectedHistoricalSession = session
                        }
                    }) {
                        sessionRow(session: session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sessionRow(session: Session) -> some View {
        HStack(spacing: 12) {
            ChipIconView(size: 32, monogram: String(session.venue.prefix(2)).uppercased())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.venue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.game)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(PokerTheme.textSecondary)
                }

                HStack(spacing: 8) {
                    Text(session.dateFormatted)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text("\(session.handsCount) hands")
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textSecondary)
                    if session.status == .active {
                        Text("• LIVE")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.primaryGreen)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                if let cashOut = session.cashOut {
                    let net = cashOut - session.buyIn
                    Text(net >= 0 ? "+$\(Int(net))" : "-$\(Int(abs(net)))")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(net > 0 ? PokerTheme.primaryGreen : (net < 0 ? PokerTheme.lossRed : PokerTheme.textSecondary))
                    Text("In: $\(Int(session.buyIn))")
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textMuted)
                } else {
                    Text("In: $\(Int(session.buyIn))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("Active")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(PokerTheme.textMuted)
        }
        .pokerCard(padding: 14, cornerRadius: 14)
    }
}

extension Session {
    public var dateFormatted: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }
}
