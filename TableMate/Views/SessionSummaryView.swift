import SwiftUI
import SwiftData

public struct SessionSummaryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Session.createdAt, order: .reverse) private var allSessions: [Session]

    @Bindable public var session: Session
    public var isReviewMode: Bool
    public var onDismissToHome: (() -> Void)?

    @State private var cashOutText: String = ""
    @State private var showingStartNewSessionSheet = false
    @State private var showingHandsDetailSheet = false
    @State private var showingPaceAdjustSheet = false
    @State private var cashOutSavedFeedback = false
    @FocusState private var isCashOutFocused: Bool

    // Historical running totals across all completed sessions
    private var allCompletedSessions: [Session] {
        allSessions.filter { $0.status == .ended }
    }

    private var runningTotalIn: Double {
        allCompletedSessions.reduce(0) { $0 + $1.buyIn }
    }

    private var runningTotalOut: Double {
        allCompletedSessions.reduce(0) { $0 + ($1.cashOut ?? 0) }
    }

    private var runningNet: Double {
        runningTotalOut - runningTotalIn
    }

    private var runningTotalHands: Int {
        allCompletedSessions.reduce(0) { $0 + $1.handsCount }
    }

    public init(session: Session, isReviewMode: Bool = false, onDismissToHome: (() -> Void)? = nil) {
        self.session = session
        self.isReviewMode = isReviewMode
        self.onDismissToHome = onDismissToHome
        _cashOutText = State(initialValue: session.cashOut != nil ? "\(Int(session.cashOut!))" : "\(Int(session.buyIn))")
    }

    public var body: some View {
        ZStack {
            PokerTheme.feltGradient
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    // Header Bar
                    headerBar

                    // Session Complete Header (Matching Mockup 4)
                    summaryTitleSection

                    // Cash-out input field (if finalizing session or editing)
                    cashOutInputSection

                    // "This Session" Card (Matching Mockup 4)
                    thisSessionCard

                    // "HANDS PLAYED" Card (Matching Mockup 4)
                    handsPlayedCard

                    // Mental State Timeline
                    mentalStateTimelineCard

                    // "Running Totals" Card (Matching Mockup 4)
                    runningTotalsCard

                    // Action Buttons (New Session & View History)
                    bottomActionButtons
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationBarHidden(true)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    commitCashOutUpdate()
                }
                .fontWeight(.bold)
                .foregroundColor(PokerTheme.primaryGreen)
            }
        }
        .sheet(isPresented: $showingHandsDetailSheet) {
            SessionHandsDetailView(session: session)
        }
        .sheet(isPresented: $showingPaceAdjustSheet) {
            SessionPaceAdjustSheet(session: session)
        }
        .onAppear {
            if !isReviewMode && session.status != .ended {
                endAndFinalizeSession()
            }
        }
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        HStack {
            ChipIconView(size: 26, monogram: "TM")
            Text("Table Mate")
                .font(.system(size: 20, weight: .bold, design: .serif))
                .foregroundColor(PokerTheme.textPrimary)

            Spacer()

            if isReviewMode {
                Button("Done") {
                    dismiss()
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(PokerTheme.primaryGreen)
            } else {
                ShareLink(item: generateShareSummary()) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18))
                        .foregroundColor(PokerTheme.textSecondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Title Section (Matching Mockup 4)
    private var summaryTitleSection: some View {
        VStack(spacing: 8) {
            Text("Session Complete")
                .font(.system(size: 32, weight: .heavy))
                .foregroundColor(PokerTheme.textPrimary)

            Text("\(session.venue) \(session.game) • \(session.dateFormatted)")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(PokerTheme.textSecondary)

            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.winGold)
                Text(session.timeRangeFormatted)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(PokerTheme.textPrimary)
                Text("•")
                    .foregroundColor(PokerTheme.textMuted)
                Text(session.elapsedFormatted)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
            }

            // Net Badge (Matching Mockup 4: BREAK EVEN • Net $0)
            netBadge
        }
    }

    private var netBadge: some View {
        let net = session.net
        return HStack(spacing: 6) {
            if net == 0 {
                Text("BREAK EVEN • Net $0")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundColor(PokerTheme.primaryGreen)
            } else if net > 0 {
                Text("PROFIT • +$\(Int(net))")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundColor(PokerTheme.primaryGreen)
            } else {
                Text("LOSS • -$\(Int(abs(net)))")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundColor(PokerTheme.lossRed)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(
            net >= 0 ? PokerTheme.primaryGreen.opacity(0.18) : PokerTheme.lossRed.opacity(0.18)
        )
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(net >= 0 ? PokerTheme.primaryGreen.opacity(0.4) : PokerTheme.lossRed.opacity(0.4), lineWidth: 1)
        )
    }

    // MARK: - Cash-out Input
    private var cashOutInputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Final Cash-Out")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(PokerTheme.textMuted)

            HStack(spacing: 8) {
                Text("$")
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundColor(PokerTheme.primaryGreen)

                TextField("0", text: $cashOutText)
                    .keyboardType(.numberPad)
                    .focused($isCashOutFocused)
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundColor(PokerTheme.textPrimary)
                    .onChange(of: cashOutText) { _, newValue in
                        if let val = Double(newValue) {
                            session.cashOut = val
                            try? modelContext.save()
                        }
                    }

                Spacer()

                Button(action: {
                    commitCashOutUpdate()
                }) {
                    HStack(spacing: 4) {
                        if cashOutSavedFeedback {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(cashOutSavedFeedback ? "Saved" : "Update")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(cashOutSavedFeedback ? PokerTheme.primaryGreen : PokerTheme.cardBackground)
                    .foregroundColor(cashOutSavedFeedback ? .black : PokerTheme.primaryGreen)
                    .cornerRadius(8)
                }
            }
            .padding(12)
            .background(PokerTheme.subCardBackground)
            .cornerRadius(12)
        }
        .pokerCard(padding: 14, cornerRadius: 16)
    }

    private func commitCashOutUpdate() {
        isCashOutFocused = false
        if let val = Double(cashOutText) {
            session.cashOut = val
            try? modelContext.save()
            Task {
                await SupabaseSyncManager.shared.syncSession(session)
            }
        }
        cashOutSavedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            cashOutSavedFeedback = false
        }
    }

    // MARK: - This Session Card (Matching Mockup 4)
    private var thisSessionCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text("This Session")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                Spacer()
            }

            HStack(spacing: 12) {
                // In
                VStack(alignment: .leading, spacing: 4) {
                    Text("$\(Int(session.buyIn)) IN")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(session.buyIn))")
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)

                // Out
                VStack(alignment: .leading, spacing: 4) {
                    Text("$\(Int(session.cashOut ?? session.buyIn)) OUT")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(session.cashOut ?? session.buyIn))")
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)
            }

            // Net row
            HStack {
                Text("Net")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(PokerTheme.textSecondary)
                Spacer()
                let net = session.net
                Text(net == 0 ? "Net $0" : (net > 0 ? "+$\(Int(net))" : "-$\(Int(abs(net)))"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(net >= 0 ? PokerTheme.primaryGreen : PokerTheme.lossRed)
            }
            .padding(.top, 4)

            Divider().background(PokerTheme.cardBorder)

            // Session Start / End / Duration row
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("START")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.startTimeFormatted)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("END")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.endTimeFormatted ?? (session.status == .paused ? "Paused" : "Live"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(session.endTimeFormatted != nil ? PokerTheme.textPrimary : PokerTheme.winGold)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("DURATION")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.elapsedFormatted)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.top, 2)
        }
        .pokerCard(padding: 16, cornerRadius: 18)
    }

    // MARK: - HANDS PLAYED Card (Interactive to view details)
    private var handsPlayedCard: some View {
        Button(action: {
            showingHandsDetailSheet = true
        }) {
            VStack(spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HANDS PLAYED: \(session.handsCount)")
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundColor(PokerTheme.textPrimary)
                        Text("Touch to open & add hand details")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(PokerTheme.primaryGreen)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Text("View Hands")
                            .font(.system(size: 12, weight: .bold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                }

                // Won / Lost / Whiffed Pills
                HStack(spacing: 8) {
                    // Won
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                        Text("\(session.wonCount) Won")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PokerTheme.primaryGreen)
                    .cornerRadius(16)

                    // Lost
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                        Text("\(session.lostCount) Lost")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PokerTheme.lossRed.opacity(0.85))
                    .cornerRadius(16)

                    // Whiffed
                    HStack(spacing: 4) {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 12))
                        Text("\(session.whiffedCount) Whiffed")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PokerTheme.whiffedGrey.opacity(0.85))
                    .cornerRadius(16)
                }

                // VPIP & PFR Percentages
                HStack(spacing: 16) {
                    VStack(spacing: 2) {
                        Text("VPIP")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.textMuted)
                        Text(String(format: "%.1f%%", session.vpipPercentage))
                            .font(.system(size: 22, weight: .heavy))
                            .foregroundColor(PokerTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity)

                    Divider().frame(height: 36).background(PokerTheme.cardBorder)

                    VStack(spacing: 2) {
                        Text("PFR")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.textMuted)
                        Text(String(format: "%.1f%%", session.pfrPercentage))
                            .font(.system(size: 22, weight: .heavy))
                            .foregroundColor(PokerTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                }

                // Deal Pace & Hands Dealt Indicator
                HStack(alignment: .center) {
                    HStack(spacing: 4) {
                        Image(systemName: "gauge.with.needle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(PokerTheme.winGold)
                        Text("≈\(session.totalHandsDealt) hands dealt (\(Int(session.effectiveHandsPerHour))/hr)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(PokerTheme.textSecondary)
                    }

                    Spacer()

                    Button(action: {
                        showingPaceAdjustSheet = true
                    }) {
                        HStack(spacing: 3) {
                            Text("Adjust Pace")
                                .font(.system(size: 11, weight: .bold))
                            Image(systemName: "pencil")
                                .font(.system(size: 10))
                        }
                        .foregroundColor(PokerTheme.primaryGreen)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 2)

                // Quick preview of the most recent hand if any
                if let recentHand = session.hands.last {
                    Divider().background(PokerTheme.cardBorder)
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .foregroundColor(PokerTheme.primaryGreen)
                            .font(.system(size: 13))
                        Text(recentHand.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(PokerTheme.textSecondary)
                            .lineLimit(1)
                        Spacer()
                    }
                }

                Divider().background(PokerTheme.cardBorder)

                // Duration & Check-in cadence footer
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 12))
                    Text(session.checkInIntervalMinutes > 0
                         ? "\(session.elapsedFormatted) played • \(session.checkIns.count) check-ins • ~\(session.checkInIntervalMinutes)min/check-in"
                         : "\(session.elapsedFormatted) played • Manual chat mode (no check-in alerts)")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(PokerTheme.textMuted)
            }
            .pokerCard(padding: 16, cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Mental State Timeline
    private var mentalStateTimelineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mental State Timeline")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(PokerTheme.textSecondary)

            if session.checkIns.isEmpty {
                Text("No check-ins logged for this session.")
                    .font(.system(size: 12))
                    .foregroundColor(PokerTheme.textMuted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(session.checkIns.sorted(by: { $0.number < $1.number })) { ci in
                            VStack(spacing: 4) {
                                Text("#\(ci.number)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(PokerTheme.textMuted)

                                Text(ci.mentalState ?? "Steady")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(PokerTheme.subCardBackground)
                                    .foregroundColor(PokerTheme.textPrimary)
                                    .cornerRadius(8)
                            }
                        }
                    }
                }
            }
        }
        .pokerCard(padding: 14, cornerRadius: 16)
    }

    // MARK: - Running Totals Card (Matching Mockup 4)
    private var runningTotalsCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Running Totals • \(allCompletedSessions.count) Sessions")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                Spacer()
            }

            HStack(spacing: 12) {
                // In
                VStack(alignment: .leading, spacing: 4) {
                    Text("$\(Int(runningTotalIn)) IN")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(runningTotalIn))")
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)

                // Out
                VStack(alignment: .leading, spacing: 4) {
                    Text("$\(Int(runningTotalOut)) OUT")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("$\(Int(runningTotalOut))")
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)
            }

            // Profit & Hands
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NET PROFIT")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)

                    HStack(spacing: 4) {
                        Text(runningNet >= 0 ? "+$\(Int(runningNet))" : "-$\(Int(abs(runningNet)))")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(runningNet >= 0 ? PokerTheme.primaryGreen : PokerTheme.lossRed)
                        Image(systemName: runningNet >= 0 ? "arrow.up" : "arrow.down")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(runningNet >= 0 ? PokerTheme.primaryGreen : PokerTheme.lossRed)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)

                VStack(alignment: .leading, spacing: 2) {
                    Text("HANDS")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.textMuted)
                    Text("\(runningTotalHands) hands")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(12)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 18)
    }

    // MARK: - Action Buttons (Matching Mockup 4)
    private var bottomActionButtons: some View {
        VStack(spacing: 10) {
            // New Session button (green)
            Button(action: {
                dismiss()
                onDismissToHome?()
            }) {
                Text("New Session")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(PokerTheme.primaryGreen)
                    .cornerRadius(16)
                    .shadow(color: PokerTheme.primaryGreen.opacity(0.35), radius: 8, x: 0, y: 4)
            }

            // View History button (dark)
            Button(action: {
                dismiss()
                onDismissToHome?()
            }) {
                Text("View History")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(PokerTheme.cardBackground)
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(PokerTheme.cardBorder, lineWidth: 1)
                    )
            }
        }
    }

    private func endAndFinalizeSession() {
        session.status = .ended
        session.endedAt = Date()
        if session.cashOut == nil {
            session.cashOut = Double(cashOutText) ?? session.buyIn
        }
        try? modelContext.save()

        // Cancel all remaining scheduled check-in notifications
        NotificationManager.shared.endSession()

        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }

    private func generateShareSummary() -> String {
        return """
        Table Mate Session Summary
        Venue: \(session.venue) (\(session.game))
        Date: \(session.dateFormatted)
        Time: \(session.timeRangeFormatted)
        Duration: \(session.elapsedFormatted)
        Buy-in: $\(Int(session.buyIn)) | Cash-out: $\(Int(session.cashOut ?? session.buyIn))
        Net: \(session.net >= 0 ? "+$\(Int(session.net))" : "-$\(Int(abs(session.net)))")
        Hands Played: \(session.handsCount)
        VPIP: \(String(format: "%.1f%%", session.vpipPercentage)) | PFR: \(String(format: "%.1f%%", session.pfrPercentage))
        Won: \(session.wonCount) | Lost: \(session.lostCount) | Whiffed: \(session.whiffedCount)
        """
    }
}
