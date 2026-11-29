import SwiftUI
import SwiftData
import Combine

public struct LiveSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session

    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue

    @State private var showingCheckInSheet = false
    @State private var showingEndSessionSheet = false
    @State private var activeCheckInNumber: Int = 1
    @State private var currentDate = Date()
    @State private var timerSubscription: Cancellable?
    @State private var chatDraftText: String = ""

    @ObservedObject private var notificationManager = NotificationManager.shared

    private var currentTheme: AppTheme {
        get { AppTheme(rawValue: currentThemeRaw) ?? .pokerFelt }
        set { currentThemeRaw = newValue.rawValue }
    }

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
            Group {
                switch currentTheme {
                case .pokerFelt:
                    pokerFeltView
                case .iMessage:
                    iMessageChatView
                case .appleNotes:
                    appleNotesView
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
                timerSubscription = Timer.publish(every: 10, on: .main, in: .common)
                    .autoconnect()
                    .sink { newDate in
                        self.currentDate = newDate
                    }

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

    // MARK: - THEME 1: POKER FELT VIEW (Original Casino Look)
    private var pokerFeltView: some View {
        ZStack {
            PokerTheme.feltGradient
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    pokerHeaderBar
                    sessionHeaderCard
                    financialCard
                    performanceSection
                    handsLoggedSection
                    recentHandsSection
                    actionButtons
                    footerCaption
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
    }

    private var pokerHeaderBar: some View {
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

            themeMenuButton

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

    // MARK: - THEME 2: STEALTH iMESSAGE CHAT VIEW
    private var iMessageChatView: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // iMessage Top Contact Header Bar
                iMessageHeaderBar
                Divider().background(Color(white: 0.18))

                // Chat Messages Thread
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            Text("Today \(session.dateFormatted)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(white: 0.5))
                                .padding(.top, 8)

                            // Incoming system message: session started
                            iMessageIncomingBubble(
                                text: "Session started: \(session.venue) \(session.game)\nBuy-in: $\(Int(session.buyIn)) • Check-ins every \(session.checkInIntervalMinutes)m",
                                timestamp: session.dateFormatted
                            )

                            // Check-in & Hand Bubbles
                            ForEach(session.hands.sorted(by: { $0.createdAt < $1.createdAt })) { hand in
                                iMessageOutgoingBubble(
                                    hand: hand,
                                    timestamp: formatTime(hand.createdAt)
                                )
                            }

                            // Active Check-in prompt if running
                            if session.status == .active {
                                iMessageIncomingBubble(
                                    text: "Check-in #\(session.completedCheckInsCount + 1): \(nextCheckInRemainingFormatted)\nTap an outcome below to log in <10s.",
                                    timestamp: "Now"
                                )
                                .id("latest_prompt")
                            } else if session.status == .paused {
                                iMessageIncomingBubble(
                                    text: "Session is paused on break. Tap 'Resume' below when back at the table.",
                                    timestamp: "Paused"
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                }

                // iMessage Bottom Quick-Reply & Typing Bar
                iMessageBottomBar
            }
        }
    }

    private var iMessageHeaderBar: some View {
        HStack(spacing: 14) {
            Button(action: {
                dismiss()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Messages")
                        .font(.system(size: 17))
                }
                .foregroundColor(PokerTheme.iMessageBlue)
            }

            Spacer()

            VStack(spacing: 2) {
                // Circular contact avatar
                ZStack {
                    Circle()
                        .fill(Color(white: 0.35))
                        .frame(width: 34, height: 34)
                    Image(systemName: "person.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                }

                HStack(spacing: 4) {
                    Text("Session Log")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color(white: 0.4))
                }
            }

            Spacer()

            HStack(spacing: 14) {
                themeMenuButton
                Image(systemName: "video")
                    .font(.system(size: 18))
                    .foregroundColor(PokerTheme.iMessageBlue)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(white: 0.08))
    }

    private func iMessageIncomingBubble(text: String, timestamp: String) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.system(size: 15))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(PokerTheme.iMessageIncoming)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            Text(timestamp)
                .font(.system(size: 10))
                .foregroundColor(Color(white: 0.45))
                .padding(.bottom, 2)

            Spacer()
        }
    }

    private func iMessageOutgoingBubble(hand: Hand, timestamp: String) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            Spacer()

            Text(timestamp)
                .font(.system(size: 10))
                .foregroundColor(Color(white: 0.45))
                .padding(.bottom, 2)

            VStack(alignment: .trailing, spacing: 3) {
                let outcomeStr = hand.outcome?.title ?? (hand.isSplit ? "Split pot" : "Hand")
                let tagStr = hand.tag.isEmpty ? (hand.vpip ? "VPIP pot" : "Folded") : hand.tag
                Text("\(tagStr) — \(outcomeStr)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(PokerTheme.iMessageBlue)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var iMessageBottomBar: some View {
        VStack(spacing: 6) {
            // Quick Reply Suggestions (Looks like keyboard predictive bar)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickReplyButton("Won", outcome: .won)
                    quickReplyButton("Lost", outcome: .lost)
                    quickReplyButton("Whiffed", outcome: .whiffed)
                    quickReplyButton("Won preflop", outcome: .wonPreflop)

                    Button(action: {
                        self.activeCheckInNumber = session.completedCheckInsCount + 1
                        self.showingCheckInSheet = true
                    }) {
                        Text("+ Details")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color(white: 0.2))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }

                    Button(action: {
                        togglePauseResume()
                    }) {
                        Text(session.status == .active ? "Pause" : "Resume")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(session.status == .active ? Color(white: 0.2) : PokerTheme.winGold)
                            .foregroundColor(session.status == .active ? .white : .black)
                            .cornerRadius(14)
                    }

                    Button(action: {
                        showingEndSessionSheet = true
                    }) {
                        Text("End")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.red.opacity(0.8))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.top, 4)

            // Fake iMessage Textbox
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(Color(white: 0.45))

                HStack {
                    TextField("iMessage", text: $chatDraftText)
                        .font(.system(size: 15))
                        .foregroundColor(.white)

                    Button(action: {
                        if !chatDraftText.isEmpty {
                            quickLogHand(tag: chatDraftText, outcome: .won)
                            chatDraftText = ""
                        }
                    }) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 26))
                            .foregroundColor(chatDraftText.isEmpty ? Color(white: 0.3) : PokerTheme.iMessageBlue)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(white: 0.12))
                .cornerRadius(20)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(Color(white: 0.22), lineWidth: 1)
                )
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .background(Color(white: 0.08))
    }

    private func quickReplyButton(_ title: String, outcome: HandOutcome) -> some View {
        Button(action: {
            quickLogHand(tag: "Live Hand", outcome: outcome)
        }) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(white: 0.18))
                .foregroundColor(.white)
                .cornerRadius(14)
        }
    }

    // MARK: - THEME 3: STEALTH APPLE NOTES VIEW
    private var appleNotesView: some View {
        ZStack {
            PokerTheme.notesBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Notes Top Bar
                appleNotesHeaderBar

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Document Title & Date
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(session.dateFormatted) Notes")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundColor(.white)

                            Text("\(formatFullDate(session.date)) • \(session.venue) \(session.game)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Color(white: 0.55))

                            // Summary bullet
                            Text("• \(session.elapsedFormatted) • \(session.handsCount) hands • \(session.wonCount)W / \(session.lostCount)L / \(session.whiffedCount)Whiff • Net: $\(Int(session.net))")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(PokerTheme.notesYellow)
                                .padding(.top, 4)
                        }
                        .padding(.top, 8)

                        Divider().background(Color(white: 0.25))

                        // Bulleted list of hands
                        VStack(alignment: .leading, spacing: 10) {
                            if session.hands.isEmpty {
                                Text("• No notes logged yet. Tap '+ Hand' below.")
                                    .font(.system(size: 15))
                                    .foregroundColor(Color(white: 0.5))
                            } else {
                                ForEach(session.hands.sorted(by: { $0.createdAt > $1.createdAt })) { hand in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(PokerTheme.notesYellow)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(formatTime(hand.createdAt)): \(hand.tag.isEmpty ? "Hand" : hand.tag) (\(hand.outcome?.title ?? "Played"))")
                                                .font(.system(size: 15))
                                                .foregroundColor(.white)

                                            if let mental = hand.checkIn?.mentalState {
                                                Text("Status: \(mental)")
                                                    .font(.system(size: 12))
                                                    .foregroundColor(Color(white: 0.45))
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                }

                // Notes Bottom Toolbar
                appleNotesBottomBar
            }
        }
    }

    private var appleNotesHeaderBar: some View {
        HStack {
            Button(action: {
                dismiss()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Notes")
                        .font(.system(size: 17))
                }
                .foregroundColor(PokerTheme.notesYellow)
            }

            Spacer()

            HStack(spacing: 16) {
                themeMenuButton

                Button(action: {
                    togglePauseResume()
                }) {
                    Text(session.status == .active ? "Pause" : "Resume")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.notesYellow)
                }

                Button(action: {
                    showingEndSessionSheet = true
                }) {
                    Text("Done")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(PokerTheme.notesYellow)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PokerTheme.notesCardBackground)
    }

    private var appleNotesBottomBar: some View {
        HStack {
            Text("\(session.handsCount) Notes • Next in \(nextCheckInRemainingFormatted)")
                .font(.system(size: 12))
                .foregroundColor(Color(white: 0.5))

            Spacer()

            Button(action: {
                self.activeCheckInNumber = session.completedCheckInsCount + 1
                self.showingCheckInSheet = true
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil")
                    Text("New Note")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(PokerTheme.notesYellow)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(PokerTheme.notesCardBackground)
    }

    // MARK: - THEME PICKER MENU BUTTON
    private var themeMenuButton: some View {
        Menu {
            Section("Display Style") {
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
            Image(systemName: currentTheme == .pokerFelt ? "paintpalette" : (currentTheme == .iMessage ? "message" : "note.text"))
                .font(.system(size: 17))
                .foregroundColor(currentTheme == .pokerFelt ? PokerTheme.primaryGreen : (currentTheme == .iMessage ? PokerTheme.iMessageBlue : PokerTheme.notesYellow))
                .padding(6)
        }
    }

    // Helper for quick logging
    private func quickLogHand(tag: String, outcome: HandOutcome) {
        let hand = Hand(
            sessionId: session.id,
            tag: tag,
            vpip: true,
            pfr: outcome == .wonPreflop,
            outcome: outcome,
            createdAt: Date()
        )
        hand.session = session
        modelContext.insert(hand)
        session.hands.append(hand)
        try? modelContext.save()
    }

    private func formatTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    private func formatFullDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    // MARK: - Poker Felt Components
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

    private var performanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PERFORMANCE")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)
                .padding(.leading, 4)

            HStack(spacing: 12) {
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

    private var handsLoggedSection: some View {
        VStack(spacing: 8) {
            Text("HANDS LOGGED")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)

            HStack(spacing: 8) {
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text("H\(handNum) • \(hand.outcome?.title ?? (hand.isSplit ? "Split" : "Hand"))")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(colorForOutcome(hand.outcome))
                        }
                        .frame(width: 100, alignment: .leading)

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

    private var actionButtons: some View {
        HStack(spacing: 12) {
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
    }

    private var footerCaption: some View {
        Text("Check-ins every \(session.checkInIntervalMinutes) min • Buy-in $\(Int(session.buyIn))")
            .font(.system(size: 12))
            .foregroundColor(PokerTheme.textMuted)
            .padding(.top, 4)
    }
}
