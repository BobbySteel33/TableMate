import SwiftUI
import SwiftData
import Combine

public struct LiveSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session

    @State private var showingCheckInSheet = false
    @State private var showingEndSessionSheet = false
    @State private var activeCheckInNumber: Int = 1
    @State private var currentDate = Date()
    @State private var timerSubscription: Cancellable?

    @ObservedObject private var notificationManager = NotificationManager.shared

    public init(session: Session) {
        self.session = session
    }

    // Next check-in time calculation
    private var nextCheckInRemainingFormatted: String {
        guard session.status == .active else {
            return "Paused"
        }
        let intervalSeconds = TimeInterval(session.checkInIntervalMinutes * 60)
        let elapsed = session.elapsedSeconds
        let remainder = intervalSeconds - elapsed.truncatingRemainder(dividingBy: intervalSeconds)
        let mins = Int(remainder / 60)
        return "in \(max(1, mins))m"
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // Top Navigation Header
                        headerBar

                        // Top Session Info Card
                        sessionHeaderCard

                        // Financial Card
                        financialCard

                        // Performance (VPIP & PFR)
                        performanceSection

                        // Hands Logged (Won / Lost / Whiffed)
                        handsLoggedSection

                        // Recent Hands List
                        recentHandsSection

                        // Bottom Actions (Pause / Resume, End Session)
                        actionButtons

                        // Footer note
                        footerCaption
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingCheckInSheet) {
                CheckInSheetView(
                    session: session,
                    checkInNumber: activeCheckInNumber
                )
            }
            .sheet(isPresented: $showingEndSessionSheet) {
                NavigationStack {
                    SessionSummaryView(session: session, isReviewMode: false) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                // UI refresh timer only runs while screen is open to refresh elapsed & countdown
                timerSubscription = Timer.publish(every: 10, on: .main, in: .common)
                    .autoconnect()
                    .sink { newDate in
                        self.currentDate = newDate
                    }

                // Check if notification arrived requesting specific check-in
                if let num = notificationManager.pendingCheckInNumberToOpen {
                    self.activeCheckInNumber = num
                    self.showingCheckInSheet = true
                    notificationManager.pendingCheckInNumberToOpen = nil
                }
            }
            .onDisappear {
                timerSubscription?.cancel()
                timerSubscription = nil
            }
            .onChange(of: notificationManager.pendingCheckInNumberToOpen) { _, newNum in
                if let num = newNum {
                    self.activeCheckInNumber = num
                    self.showingCheckInSheet = true
                    notificationManager.pendingCheckInNumberToOpen = nil
                }
            }
        }
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                ChipIconView(size: 26, monogram: "TM")
                Text("Table Mate")
                    .font(.system(size: 20, weight: .bold, design: .serif))
                    .foregroundColor(PokerTheme.textPrimary)

                if session.status == .active {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(PokerTheme.primaryGreen)
                            .frame(width: 7, height: 7)
                        Text("Live")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.primaryGreen)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(PokerTheme.primaryGreen.opacity(0.15))
                    .cornerRadius(8)
                } else if session.status == .paused {
                    Text("Paused")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(PokerTheme.winGold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PokerTheme.winGold.opacity(0.15))
                        .cornerRadius(8)
                }
            }

            Spacer()

            // Quick trigger check-in button (allows player to log hand whenever desired)
            Button(action: {
                self.activeCheckInNumber = session.completedCheckInsCount + 1
                self.showingCheckInSheet = true
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("Log Hand")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(PokerTheme.primaryGreen)
                .cornerRadius(12)
            }

            Button(action: {
                dismiss()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(PokerTheme.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Session Header Card (Matching Mockup 3)
    private var sessionHeaderCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(session.venue) \(session.game)")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundColor(PokerTheme.textPrimary)

                HStack(spacing: 6) {
                    Text(session.dateFormatted)
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.status == .active ? "Live Session" : "Paused Break")
                        .foregroundColor(session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold)
                }
                .font(.system(size: 14, weight: .medium))
            }

            HStack(spacing: 24) {
                // Elapsed
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 18))
                        .foregroundColor(PokerTheme.primaryGreen)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Elapsed")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(PokerTheme.textMuted)
                        Text(session.elapsedFormatted)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(PokerTheme.textPrimary)
                    }
                }

                // Next Check-in
                HStack(spacing: 8) {
                    Image(systemName: "stopwatch")
                        .font(.system(size: 18))
                        .foregroundColor(PokerTheme.primaryGreen)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Next check-in")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(PokerTheme.textMuted)
                        Text(nextCheckInRemainingFormatted)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pokerCard(padding: 18, cornerRadius: 18)
    }

    // MARK: - Financial Card (Matching Mockup 3)
    private var financialCard: some View {
        VStack(spacing: 8) {
            HStack {
                Text("$\(Int(session.buyIn)) In • $\(Int(session.cashOut ?? session.buyIn)) Out")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)

                Spacer()

                let net = (session.cashOut ?? session.buyIn) - session.buyIn
                if net == 0 {
                    HStack(spacing: 4) {
                        Text("⚖️")
                        Text("Break Even • $0")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(PokerTheme.primaryGreen.opacity(0.15))
                    .cornerRadius(8)
                } else if net > 0 {
                    HStack(spacing: 4) {
                        Text("Up +$\(Int(net))")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(PokerTheme.primaryGreen.opacity(0.15))
                    .cornerRadius(8)
                } else {
                    HStack(spacing: 4) {
                        Text("Down -$\(Int(abs(net)))")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(PokerTheme.lossRed)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(PokerTheme.lossRed.opacity(0.15))
                    .cornerRadius(8)
                }
            }

            HStack {
                Text("Net: \(session.cashOut != nil ? (session.net >= 0 ? "+$\(Int(session.net))" : "-$\(Int(abs(session.net)))") : "Even")")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(PokerTheme.textSecondary)
                Spacer()
            }
        }
        .pokerCard(padding: 14, cornerRadius: 14)
    }

    // MARK: - PERFORMANCE (VPIP & PFR)
    private var performanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PERFORMANCE")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)
                .padding(.leading, 4)

            HStack(spacing: 12) {
                // VPIP Card
                VStack(spacing: 4) {
                    Text("VPIP")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("\(session.vpipCount)")
                        .font(.system(size: 38, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                    Text(String(format: "%.1f%% VPIP", session.vpipPercentage))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(PokerTheme.cardBackground)
                .cornerRadius(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(PokerTheme.cardBorder, lineWidth: 1)
                )

                // PFR Card
                VStack(spacing: 4) {
                    Text("PFR")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("\(session.pfrCount)")
                        .font(.system(size: 38, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                    Text(String(format: "%.1f%% PFR", session.pfrPercentage))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(PokerTheme.cardBackground)
                .cornerRadius(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(PokerTheme.cardBorder, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - HANDS LOGGED (Won / Lost / Whiffed)
    private var handsLoggedSection: some View {
        VStack(spacing: 8) {
            Text("HANDS LOGGED")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)

            HStack(spacing: 8) {
                // Won badge
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                    Text("\(session.wonCount) Won")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(PokerTheme.primaryGreen)
                .cornerRadius(20)

                // Lost badge
                HStack(spacing: 4) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                    Text("\(session.lostCount) Lost")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(PokerTheme.lossRed.opacity(0.85))
                .cornerRadius(20)

                // Whiffed badge
                HStack(spacing: 4) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 13))
                    Text("\(session.whiffedCount) Whiffed")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(PokerTheme.whiffedGrey.opacity(0.85))
                .cornerRadius(20)
            }

            Text("\(session.handsCount) hands • ≈\(session.handsDealtEstimate) hands dealt")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(PokerTheme.textMuted)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .pokerCard(padding: 14, cornerRadius: 16)
    }

    // MARK: - RECENT HANDS (Matching Mockup 3)
    private var recentHandsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RECENT HANDS")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text("\(session.hands.count) logged")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(PokerTheme.textSecondary)
            }

            if session.hands.isEmpty {
                VStack(spacing: 8) {
                    Text("No hands logged yet.")
                        .font(.system(size: 14))
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("When a check-in arrives (or tap 'Log Hand' above), record hands played in seconds.")
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                let sortedHands = session.hands.sorted(by: { $0.createdAt > $1.createdAt })
                ForEach(Array(sortedHands.prefix(5).enumerated()), id: \.element.id) { index, hand in
                    let handNum = sortedHands.count - index
                    HStack(alignment: .top, spacing: 10) {
                        // Hand number & outcome
                        VStack(alignment: .leading, spacing: 2) {
                            Text("H\(handNum) • \(hand.outcome?.title ?? (hand.isSplit ? "Split" : "Hand"))")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(colorForOutcome(hand.outcome))
                        }
                        .frame(width: 100, alignment: .leading)

                        // Hand tag details
                        Text(hand.tag.isEmpty ? (hand.vpip ? "VPIP pot" : "Folded pre") : hand.tag)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(PokerTheme.textPrimary)
                            .lineLimit(2)

                        Spacer()
                    }
                    .padding(.vertical, 8)
                    Divider().background(PokerTheme.cardBorder)
                }
            }
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    private func colorForOutcome(_ outcome: HandOutcome?) -> Color {
        guard let outcome = outcome else { return PokerTheme.textSecondary }
        switch outcome {
        case .won, .wonPreflop: return PokerTheme.primaryGreen
        case .lost: return PokerTheme.lossRed
        case .whiffed: return PokerTheme.whiffedGrey
        }
    }

    // MARK: - Action Buttons (Pause / Resume & End Session)
    private var actionButtons: some View {
        HStack(spacing: 12) {
            // Pause / Resume Break button
            Button(action: {
                togglePauseResume()
            }) {
                HStack(spacing: 8) {
                    Image(systemName: session.status == .active ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text(session.status == .active ? "Pause" : "Resume")
                        .font(.system(size: 16, weight: .heavy))
                }
                .foregroundColor(session.status == .active ? PokerTheme.textPrimary : .black)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(session.status == .active ? PokerTheme.subCardBackground : PokerTheme.winGold)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(PokerTheme.cardBorder, lineWidth: 1)
                )
            }

            // End Session button
            Button(action: {
                showingEndSessionSheet = true
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text("End Session")
                        .font(.system(size: 16, weight: .heavy))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(red: 16/255, green: 70/255, blue: 38/255))
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(PokerTheme.primaryGreen.opacity(0.6), lineWidth: 1)
                )
            }
        }
    }

    private func togglePauseResume() {
        if session.status == .active {
            session.status = .paused
            session.pausedAt = Date()
            // Cancel remaining scheduled prompts
            NotificationManager.shared.pauseSession()
        } else if session.status == .paused {
            session.status = .active
            if let pausedAt = session.pausedAt {
                session.totalPausedSeconds += Date().timeIntervalSince(pausedAt)
                session.pausedAt = nil
            }
            // Resume prompts restarting the clock from now
            NotificationManager.shared.resumeSession(
                session: session,
                completedCheckInsCount: session.completedCheckInsCount
            )
        }
        try? modelContext.save()
    }

    private var footerCaption: some View {
        Text("Check-ins every \(session.checkInIntervalMinutes) min • Buy-in $\(Int(session.buyIn))")
            .font(.system(size: 12))
            .foregroundColor(PokerTheme.textMuted)
            .padding(.top, 4)
    }
}
