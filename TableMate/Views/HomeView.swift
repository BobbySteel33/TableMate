import SwiftUI
import SwiftData

public struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]

    @State private var showingNewSessionSheet = false
    @State private var activeLiveSession: Session?
    @State private var selectedHistoricalSession: Session?
    @State private var showingPastSessionsSheet = false
    @State private var showingSettingsSheet = false
    @State private var showingSettingsAlert = false
    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue

    private var currentTheme: AppTheme {
        get { AppTheme(rawValue: currentThemeRaw) ?? .pokerFelt }
        set { currentThemeRaw = newValue.rawValue }
    }

    @ObservedObject private var notificationManager = NotificationManager.shared

    private var pastEndedSessions: [Session] {
        sessions.filter { $0.status == .ended }
    }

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

    private var totalEstimatedHandsDealt: Int {
        sessions.reduce(0) { $0 + $1.totalHandsDealt }
    }

    private var totalVpipHands: Int {
        sessions.reduce(0) { $0 + $1.vpipCount }
    }

    private var overallVpipPercentage: Double {
        guard totalEstimatedHandsDealt > 0 else { return 0.0 }
        return min(100.0, (Double(totalVpipHands) / Double(totalEstimatedHandsDealt)) * 100.0)
    }

    private var totalPfrHands: Int {
        sessions.reduce(0) { $0 + $1.pfrCount }
    }

    private var overallPfrPercentage: Double {
        guard totalEstimatedHandsDealt > 0 else { return 0.0 }
        return min(100.0, (Double(totalPfrHands) / Double(totalEstimatedHandsDealt)) * 100.0)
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

                        // Start New Session & Web Replayer/Analyzer Hub Buttons
                        VStack(spacing: 10) {
                            newSessionButton
                            webHubButton
                        }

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
            .sheet(isPresented: $showingPastSessionsSheet) {
                PastSessionsListView()
            }
            .sheet(isPresented: $showingSettingsSheet) {
                AppSettingsSheetView()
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
            .onChange(of: notificationManager.pendingCheckInNumberToOpen) { _, newNum in
                guard newNum != nil else { return }
                if activeLiveSession == nil {
                    if let live = sessions.first(where: { $0.status == .active || $0.status == .paused }) {
                        activeLiveSession = live
                    }
                }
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

            Button(action: {
                showingSettingsSheet = true
            }) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 15))
                    .foregroundColor(PokerTheme.textSecondary)
                    .padding(8)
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
        HStack(spacing: 12) {
            Button(action: {
                activeLiveSession = session
            }) {
                HStack(spacing: 12) {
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
                        Text("\(session.venue) • \(session.game)")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(PokerTheme.textPrimary)
                        Text("Started \(session.startTimeFormatted) • \(session.elapsedFormatted)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(PokerTheme.textSecondary)
                    }

                    Spacer()
                }
            }
            .buttonStyle(.plain)

            Button(action: {
                toggleSessionPause(session)
            }) {
                HStack(spacing: 5) {
                    Image(systemName: session.status == .active ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(session.status == .active ? "Pause" : "Resume")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(session.status == .active ? PokerTheme.winGold : .black)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(session.status == .active ? PokerTheme.winGold.opacity(0.18) : PokerTheme.winGold)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(PokerTheme.winGold.opacity(0.5), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button(action: {
                activeLiveSession = session
            }) {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(PokerTheme.primaryGreen)
            }
            .buttonStyle(.plain)
        }
        .pokerCard(padding: 14, cornerRadius: 14)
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

    // MARK: - Replayer & Database Analyzer Web Hub Button
    private var webHubButton: some View {
        Button(action: {
            if let url = URL(string: "https://bobbysteel33.github.io/TableMate/") {
                openURL(url)
            }
        }) {
            HStack(spacing: 10) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(PokerTheme.winGold)
                VStack(alignment: .leading, spacing: 1) {
                    Text("REPLAYER & DATABASE ANALYZER")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                        .tracking(0.3)
                    Text("Open Web Hub • Hand Replayer, 13×13 Matrix & Leaks")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(PokerTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(PokerTheme.winGold)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(PokerTheme.cardBackground)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(PokerTheme.winGold.opacity(0.45), lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sessions List Section
    private var sessionsListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Past Sessions")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)

                Spacer()

                if !pastEndedSessions.isEmpty {
                    Button(action: {
                        showingPastSessionsSheet = true
                    }) {
                        HStack(spacing: 4) {
                            Text("Open All (\(pastEndedSessions.count))")
                                .font(.system(size: 13, weight: .bold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(PokerTheme.primaryGreen)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(8)
                    }
                }
            }

            if pastEndedSessions.isEmpty {
                VStack(spacing: 10) {
                    Text("No past sessions recorded yet")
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
                // Show ONLY the most recent session directly on home (touch to open)
                if let latest = pastEndedSessions.first {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("MOST RECENT SESSION")
                                .font(.system(size: 10, weight: .black))
                                .foregroundColor(PokerTheme.textMuted)
                            Spacer()
                            Text("Touch to open")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(PokerTheme.primaryGreen)
                        }
                        .padding(.horizontal, 4)

                        Button(action: {
                            selectedHistoricalSession = latest
                        }) {
                            sessionRow(session: latest)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Dedicated Open Past Sessions button
                Button(action: {
                    showingPastSessionsSheet = true
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 20))
                            .foregroundColor(PokerTheme.primaryGreen)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open Past Sessions History")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(PokerTheme.textPrimary)
                            Text("\(pastEndedSessions.count) sessions recorded • Tap to view all")
                                .font(.system(size: 12))
                                .foregroundColor(PokerTheme.textSecondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(PokerTheme.textMuted)
                    }
                    .padding(14)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(PokerTheme.cardBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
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

                HStack(spacing: 6) {
                    Text(session.dateFormatted)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.timeRangeFormatted)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(PokerTheme.textSecondary)
                }

                HStack(spacing: 6) {
                    Text("\(session.handsCount) hands")
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.elapsedFormatted)
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textMuted)
                    if session.status == .active {
                        Text("• LIVE")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.primaryGreen)
                    } else if session.status == .paused {
                        Text("• PAUSED")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.winGold)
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

    private func toggleSessionPause(_ session: Session) {
        if session.status == .active {
            session.status = .paused
            session.pausedAt = Date()
            NotificationManager.shared.pauseSession()
        } else if session.status == .paused {
            session.status = .active
            if let pausedAt = session.pausedAt {
                session.totalPausedSeconds += Date().timeIntervalSince(pausedAt)
                session.pausedAt = nil
            }
            NotificationManager.shared.resumeSession(
                session: session,
                completedCheckInsCount: session.completedCheckInsCount
            )
        }
        try? modelContext.save()
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }
}

// MARK: - Dedicated Past Sessions List View
public struct PastSessionsListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Session.createdAt, order: .reverse) private var allSessions: [Session]

    @State private var searchText: String = ""

    private var pastSessions: [Session] {
        let ended = allSessions.filter { $0.status == .ended }
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return ended
        }
        let q = searchText.lowercased()
        return ended.filter {
            $0.venue.lowercased().contains(q) ||
            $0.game.lowercased().contains(q) ||
            $0.dateFormatted.lowercased().contains(q)
        }
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 12) {
                        if pastSessions.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "folder")
                                    .font(.system(size: 42))
                                    .foregroundColor(PokerTheme.textMuted)
                                Text(searchText.isEmpty ? "No past sessions recorded" : "No matching sessions found")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(PokerTheme.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 54)
                        } else {
                            ForEach(pastSessions) { session in
                                NavigationLink {
                                    SessionSummaryView(session: session, isReviewMode: true)
                                } label: {
                                    sessionCard(session: session)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Past Sessions (\(pastSessions.count))")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search by venue or game")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .fontWeight(.bold)
                }
            }
        }
    }

    private func sessionCard(session: Session) -> some View {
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

                HStack(spacing: 6) {
                    Text(session.dateFormatted)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.timeRangeFormatted)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(PokerTheme.textSecondary)
                }

                HStack(spacing: 6) {
                    Text("\(session.handsCount) hands")
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.elapsedFormatted)
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textMuted)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                if let cashOut = session.cashOut {
                    let net = cashOut - session.buyIn
                    Text(net >= 0 ? "+$\(Int(net))" : "-$\(Int(abs(net)))")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(net > 0 ? PokerTheme.primaryGreen : (net < 0 ? PokerTheme.lossRed : PokerTheme.textSecondary))
                    Text("In: $\(Int(session.buyIn)) • Out: $\(Int(cashOut))")
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textMuted)
                } else {
                    Text("In: $\(Int(session.buyIn))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(PokerTheme.textSecondary)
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
