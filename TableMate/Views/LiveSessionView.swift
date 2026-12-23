import SwiftUI
import SwiftData
import Combine
import UIKit

public struct PendingHandMessage: Identifiable {
    public let id = UUID()
    public var tag: String
    public var selectedOutcome: HandOutcome?
}

public struct ChatStatusEntry: Identifiable {
    public let id = UUID()
    public var userText: String
    public var botReply: String
    public var timestamp: Date = Date()
}

public struct LiveSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Bindable public var session: Session

    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue
    @AppStorage("stealth_chat_font_scale") private var stealthChatFontScale: Double = 1.0

    @State private var showingCheckInSheet = false
    @State private var isCheckInSheetIntervalMode: Bool = true
    @State private var showingEndSessionSheet = false
    @State private var activeCheckInNumber: Int = 1
    @State private var currentDate = Date()
    @State private var timerSubscription: Cancellable?
    @State private var chatDraftText: String = ""
    @State private var pendingHandMessage: PendingHandMessage? = nil
    @State private var pendingHandQueue: [PendingHandMessage] = []
    @State private var pendingBatchTotal: Int = 0
    @State private var pendingBatchIndex: Int = 0
    @State private var pendingIntervalCheckInNumber: Int? = nil
    @State private var chatStatusEntries: [ChatStatusEntry] = []
    @State private var lastAutoPromptedInterval: Int = 0
    @State private var showingHandsDetailSheet: Bool = false

    // Timed break & check-in-before-restarting state
    @State private var breakEndDate: Date? = nil
    @State private var breakDurationMinutes: Int? = nil
    @State private var showBreakRestartCheckIn: Bool = false

    @ObservedObject private var notificationManager = NotificationManager.shared

    private var currentTheme: AppTheme {
        get { AppTheme(rawValue: currentThemeRaw) ?? .pokerFelt }
        set { currentThemeRaw = newValue.rawValue }
    }

    private func chatFont(_ baseSize: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let clampedScale = max(1.0, min(1.8, stealthChatFontScale))
        return .system(size: baseSize * CGFloat(clampedScale), weight: weight, design: design)
    }

    private var breakRemainingFormatted: String? {
        _ = currentDate
        guard session.status == .paused, let endDate = breakEndDate else { return nil }
        let remaining = endDate.timeIntervalSince(currentDate)
        if remaining <= 0 { return "Time's up" }
        let mins = Int(ceil(remaining / 60))
        return "\(mins)m left"
    }

    public init(session: Session) {
        self.session = session
    }

    private var dueCheckInNumber: Int? {
        guard session.status == .active, session.checkInIntervalMinutes > 0 else { return nil }
        let intervalSeconds = TimeInterval(session.checkInIntervalMinutes * 60)
        let elapsedIntervals = Int(session.elapsedSeconds / intervalSeconds)
        guard elapsedIntervals > session.completedCheckInsCount else { return nil }
        return session.completedCheckInsCount + 1
    }

    private var nextCheckInRemainingFormatted: String {
        _ = currentDate
        guard session.status == .active else {
            return "Paused"
        }
        guard session.checkInIntervalMinutes > 0 else {
            return "Off"
        }
        if dueCheckInNumber != nil {
            return "Due now"
        }
        let intervalSeconds = TimeInterval(max(1, session.checkInIntervalMinutes) * 60)
        let elapsed = session.elapsedSeconds
        let remainder = intervalSeconds - elapsed.truncatingRemainder(dividingBy: intervalSeconds)
        let mins = Int(ceil(remainder / 60))
        return "in \(max(1, mins))m"
    }

    private func openMoodCheckIn(number: Int) {
        self.activeCheckInNumber = number
        if self.currentTheme == .iMessage {
            self.pendingIntervalCheckInNumber = number
        } else {
            self.isCheckInSheetIntervalMode = true
            self.showingCheckInSheet = true
        }
    }

    private func checkForDueIntervalPrompt() {
        guard session.status == .active, session.checkInIntervalMinutes > 0 else { return }
        let intervalSeconds = TimeInterval(session.checkInIntervalMinutes * 60)
        let elapsedIntervals = Int(session.elapsedSeconds / intervalSeconds)
        guard elapsedIntervals > session.completedCheckInsCount else { return }
        guard elapsedIntervals > lastAutoPromptedInterval else { return }
        guard !showingCheckInSheet && !showingEndSessionSheet && !showingHandsDetailSheet else { return }

        lastAutoPromptedInterval = elapsedIntervals
        let targetNumber = session.completedCheckInsCount + 1

        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.warning)

        openMoodCheckIn(number: targetNumber)
    }

    private func checkForBreakCheckInDue() {
        guard session.status == .paused else { return }
        if let endDate = breakEndDate, Date() >= endDate, !showBreakRestartCheckIn {
            showBreakRestartCheckIn = true
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.warning)
        }
    }

    private func startTimedBreak(durationMinutes: Int?, userText: String) {
        if session.status == .active {
            session.status = .paused
            session.pausedAt = Date()
        }
        self.breakDurationMinutes = durationMinutes
        self.showBreakRestartCheckIn = false

        let reply: String
        if let mins = durationMinutes, mins > 0 {
            let targetEnd = Date().addingTimeInterval(TimeInterval(mins * 60))
            self.breakEndDate = targetEnd
            NotificationManager.shared.scheduleBreakCheckIn(session: session, durationMinutes: mins)
            reply = "⏸️ Clock paused for a \(mins)-min break (until \(formatTime(targetEnd))). I'll check in with you before restarting the clock."
        } else {
            self.breakEndDate = nil
            NotificationManager.shared.pauseSession()
            reply = "⏸️ Clock paused for your break. I won't restart the clock until you confirm you're ready."
        }

        chatStatusEntries.append(ChatStatusEntry(userText: userText, botReply: reply))
        try? modelContext.save()
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }

    private func extendBreak(byMinutes extraMinutes: Int) {
        let newEnd = Date().addingTimeInterval(TimeInterval(extraMinutes * 60))
        self.breakEndDate = newEnd
        self.breakDurationMinutes = extraMinutes
        self.showBreakRestartCheckIn = false
        NotificationManager.shared.scheduleBreakCheckIn(session: session, durationMinutes: extraMinutes)
        chatStatusEntries.append(
            ChatStatusEntry(
                userText: "+\(extraMinutes) min more",
                botReply: "⏸️ Stayed paused — I'll check in again in \(extraMinutes)m (at \(formatTime(newEnd))) before restarting the clock."
            )
        )
    }

    private func confirmRestartClockFromBreak() {
        self.breakEndDate = nil
        self.breakDurationMinutes = nil
        self.showBreakRestartCheckIn = false
        if session.status == .paused {
            togglePauseResume()
        }
        chatStatusEntries.append(
            ChatStatusEntry(
                userText: "Restart clock",
                botReply: session.checkInIntervalMinutes > 0
                    ? "▶️ Session clock restarted! Welcome back — next check-in \(nextCheckInRemainingFormatted)."
                    : "▶️ Session clock restarted! Welcome back — chat is ready for your hands."
            )
        )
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
                    checkInNumber: activeCheckInNumber,
                    isIntervalCheckIn: isCheckInSheetIntervalMode
                )
            }
            .sheet(isPresented: $showingEndSessionSheet) {
                NavigationStack {
                    SessionSummaryView(session: session, isReviewMode: false) {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingHandsDetailSheet) {
                SessionHandsDetailView(session: session)
            }
            .onAppear {
                timerSubscription = Timer.publish(every: 5, on: .main, in: .common)
                    .autoconnect()
                    .sink { newDate in
                        self.currentDate = newDate
                        self.checkForDueIntervalPrompt()
                        self.checkForBreakCheckInDue()
                    }

                if notificationManager.pendingBreakCheckInToOpen {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if self.session.status == .paused {
                            self.showBreakRestartCheckIn = true
                        }
                        self.notificationManager.pendingBreakCheckInToOpen = false
                    }
                }

                // If opened from notification tap, delay slightly to let view presentation finish
                if let num = notificationManager.pendingCheckInNumberToOpen {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        self.lastAutoPromptedInterval = max(self.lastAutoPromptedInterval, num)
                        self.openMoodCheckIn(number: num)
                        self.notificationManager.pendingCheckInNumberToOpen = nil
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.checkForDueIntervalPrompt()
                        self.checkForBreakCheckInDue()
                    }
                }
            }
            .onDisappear {
                timerSubscription?.cancel()
                timerSubscription = nil
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    self.currentDate = Date()
                    self.checkForDueIntervalPrompt()
                    self.checkForBreakCheckInDue()
                }
            }
            .onChange(of: notificationManager.pendingBreakCheckInToOpen) { _, isDue in
                if isDue {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if self.session.status == .paused {
                            self.showBreakRestartCheckIn = true
                        }
                        self.notificationManager.pendingBreakCheckInToOpen = false
                    }
                }
            }
            .onChange(of: notificationManager.pendingCheckInNumberToOpen) { _, newNum in
                if let num = newNum {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        self.lastAutoPromptedInterval = max(self.lastAutoPromptedInterval, num)
                        self.openMoodCheckIn(number: num)
                        self.notificationManager.pendingCheckInNumberToOpen = nil
                    }
                }
            }
        }
    }

    // MARK: - THEME 1: POKER FELT VIEW
    private var pokerFeltView: some View {
        ZStack {
            PokerTheme.feltGradient
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    pokerHeaderBar
                    sessionHeaderCard
                    if let dueNum = dueCheckInNumber {
                        dueMoodCheckInCard(checkInNumber: dueNum)
                    }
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

    private func dueMoodCheckInCard(checkInNumber: Int) -> some View {
        let positiveStates = ["Feeling Good", "Focused / Sharp", "Patient / Calm"]
        let alertStates = ["Bored / Restless", "Tilted / Frustrated", "Fatigued / Tired"]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "bell.badge.fill")
                        .foregroundColor(PokerTheme.winGold)
                        .font(.system(size: 16, weight: .bold))
                    Text("CHECK-IN #\(checkInNumber) DUE")
                        .font(.system(size: 12, weight: .black))
                        .foregroundColor(PokerTheme.winGold)
                }

                Spacer()

                Button(action: {
                    openMoodCheckIn(number: checkInNumber)
                }) {
                    Text("Full Check-in")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(PokerTheme.winGold)
                        .cornerRadius(8)
                }
            }

            Text("How are you feeling right now? Tap your current mood:")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(PokerTheme.textPrimary)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(positiveStates, id: \.self) { state in
                        Button(action: {
                            recordIntervalCheckIn(number: checkInNumber, mentalState: state)
                        }) {
                            Text(state)
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 6)
                                .background(PokerTheme.primaryGreen)
                                .cornerRadius(10)
                        }
                    }
                }

                HStack(spacing: 8) {
                    ForEach(alertStates, id: \.self) { state in
                        Button(action: {
                            recordIntervalCheckIn(number: checkInNumber, mentalState: state)
                        }) {
                            Text(state)
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 6)
                                .background(PokerTheme.lossRed.opacity(0.85))
                                .cornerRadius(10)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(PokerTheme.winGold.opacity(0.10))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(PokerTheme.winGold.opacity(0.5), lineWidth: 1.5)
        )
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
                togglePauseResume()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: session.status == .active ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(session.status == .active ? "Pause" : "Resume")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(session.status == .active ? PokerTheme.winGold : .black)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(session.status == .active ? PokerTheme.winGold.opacity(0.18) : PokerTheme.winGold)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 1)
                )
            }

            Button(action: {
                self.isCheckInSheetIntervalMode = false
                self.showingCheckInSheet = true
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("Log")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(PokerTheme.primaryGreen)
                .cornerRadius(10)
            }

            Button(action: {
                showingEndSessionSheet = true
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("End")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(PokerTheme.lossRed.opacity(0.9))
                .cornerRadius(10)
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

    // MARK: - THEME 2: CONVERSATIONAL STEALTH iMESSAGE VIEW
    private var iMessageChatView: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            VStack(spacing: 0) {
                iMessageHeaderBar
                Divider().background(Color(white: 0.18))

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            Text("Today \(session.dateFormatted)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(white: 0.45))
                                .padding(.top, 8)

                            // Initial welcome message
                            iMessageIncomingBubble(
                                text: session.checkInIntervalMinutes > 0
                                    ? "Session started: \(session.venue) \(session.game)\nBuy-in: $\(Int(session.buyIn)) • Check-ins every \(session.checkInIntervalMinutes)m"
                                    : "Session started: \(session.venue) \(session.game)\nBuy-in: $\(Int(session.buyIn)) • Check-ins: None (Manual chat)",
                                timestamp: session.dateFormatted
                            )

                            // Previously completed hands
                            ForEach(session.hands.sorted(by: { $0.createdAt < $1.createdAt })) { hand in
                                iMessageOutgoingBubble(
                                    text: hand.tag.isEmpty ? "Hand #\(hand.outcome?.title ?? "Played")" : hand.tag,
                                    timestamp: formatTime(hand.createdAt)
                                )
                                iMessageIncomingBubble(
                                    text: "Outcome: \(hand.outcome?.title ?? (hand.isSplit ? "Split pot" : "Recorded")) \(hand.effectivePfr ? "(PFR)" : "")",
                                    timestamp: formatTime(hand.createdAt)
                                )
                            }

                            // Previously answered mood check-ins
                            ForEach(session.checkIns.filter { $0.answeredAt != nil }.sorted(by: { ($0.answeredAt ?? $0.scheduledAt) < ($1.answeredAt ?? $1.scheduledAt) })) { ci in
                                iMessageIncomingBubble(
                                    text: "✅ Check-in #\(ci.number) Mood: \(ci.mentalState ?? "Recorded")",
                                    timestamp: formatTime(ci.answeredAt ?? ci.scheduledAt)
                                )
                            }

                            // Zero-hand interval notes & status confirmations
                            ForEach(chatStatusEntries) { entry in
                                iMessageOutgoingBubble(
                                    text: entry.userText,
                                    timestamp: formatTime(entry.timestamp)
                                )
                                iMessageIncomingBubble(
                                    text: entry.botReply,
                                    timestamp: formatTime(entry.timestamp)
                                )
                            }

                            // Active pending hand conversation in progress
                            if let pending = pendingHandMessage {
                                iMessageOutgoingBubble(text: pending.tag, timestamp: "Just now")
                                    .id("pending_user_bubble")

                                iMessageQuestionBubble(pending: pending)
                                    .id("pending_bot_bubble")
                            }

                            // Active pending interval check-in prompt (asks for mental state)
                            if let checkInNum = pendingIntervalCheckInNumber {
                                iMessageIntervalCheckInBubble(number: checkInNum)
                                    .id("pending_checkin_bubble")
                            } else if session.status == .active && pendingHandMessage == nil {
                                if session.checkInIntervalMinutes == 0 {
                                    Button(action: {
                                        self.pendingIntervalCheckInNumber = session.completedCheckInsCount + 1
                                    }) {
                                        iMessageIncomingBubble(
                                            text: "💬 Ready for hands — type any hand below (Return for multiple), say 'break for 10' to pause, or tap here anytime to log mood.",
                                            timestamp: "Live"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .id("latest_checkin_prompt")
                                } else {
                                    Button(action: {
                                        self.pendingIntervalCheckInNumber = session.completedCheckInsCount + 1
                                    }) {
                                        iMessageIncomingBubble(
                                            text: "🔔 Check-in #\(session.completedCheckInsCount + 1) (\(nextCheckInRemainingFormatted))\nTap here to record mood, type a hand, say 'break for 10', or reply '0' if folded all.",
                                            timestamp: "Interval"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .id("latest_checkin_prompt")
                                }
                            } else if session.status == .paused {
                                iMessageBreakCheckInBubble
                                    .id("break_checkin_bubble")
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .onChange(of: session.hands.count) { _, _ in
                        withAnimation {
                            proxy.scrollTo(pendingHandMessage != nil ? "pending_bot_bubble" : "latest_checkin_prompt", anchor: .bottom)
                        }
                    }
                    .onChange(of: chatStatusEntries.count) { _, _ in
                        withAnimation {
                            if session.status == .paused {
                                proxy.scrollTo("break_checkin_bubble", anchor: .bottom)
                            } else {
                                proxy.scrollTo(pendingIntervalCheckInNumber != nil ? "pending_checkin_bubble" : "latest_checkin_prompt", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: pendingHandMessage?.id) { _, _ in
                        withAnimation {
                            proxy.scrollTo("pending_bot_bubble", anchor: .bottom)
                        }
                    }
                    .onChange(of: pendingIntervalCheckInNumber) { _, newNum in
                        if newNum != nil {
                            withAnimation {
                                proxy.scrollTo("pending_checkin_bubble", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: showBreakRestartCheckIn) { _, isDue in
                        if isDue {
                            withAnimation {
                                proxy.scrollTo("break_checkin_bubble", anchor: .bottom)
                            }
                        }
                    }
                }

                // 100% Real iMessage Bottom Bar (Zero floating preset buttons)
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

            HStack(spacing: 10) {
                themeMenuButton

                Button(action: {
                    showingEndSessionSheet = true
                }) {
                    Text("End")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.red)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.18))
                        .cornerRadius(8)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(white: 0.08))
    }

    private func iMessageIncomingBubble(text: String, timestamp: String) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            Text(text)
                .font(chatFont(15))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(PokerTheme.iMessageIncoming)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            Text(timestamp)
                .font(chatFont(10))
                .foregroundColor(Color(white: 0.45))
                .padding(.bottom, 2)

            Spacer()
        }
    }

    private func iMessageOutgoingBubble(text: String, timestamp: String) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            Spacer()

            Text(timestamp)
                .font(chatFont(10))
                .foregroundColor(Color(white: 0.45))
                .padding(.bottom, 2)

            Text(text)
                .font(chatFont(15, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(PokerTheme.iMessageBlue)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    // Interactive Break Check-In Bubble (checks in before restarting clock)
    private var iMessageBreakCheckInBubble: some View {
        let isTimeUp = showBreakRestartCheckIn || (breakEndDate != nil && currentDate >= breakEndDate!)
        let minsText = breakDurationMinutes.map { "\($0)-min " } ?? ""

        return HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: isTimeUp ? "alarm.fill" : "pause.circle.fill")
                        .foregroundColor(PokerTheme.winGold)
                        .font(chatFont(16, weight: .bold))
                    Text(isTimeUp ? "Break Time Up — Check In" : "Session Paused (On Break)")
                        .font(chatFont(15, weight: .bold))
                        .foregroundColor(PokerTheme.winGold)
                }

                if isTimeUp {
                    Text("Your \(minsText)break is up. Ready to restart the session clock?")
                        .font(chatFont(14))
                        .foregroundColor(.white)
                } else if let remaining = breakRemainingFormatted {
                    Text("Break in progress (\(remaining)). I'll check in with you before restarting the clock.")
                        .font(chatFont(14))
                        .foregroundColor(Color(white: 0.88))
                } else {
                    Text("Session clock is paused. Tap below when you're back at the table to restart.")
                        .font(chatFont(14))
                        .foregroundColor(Color(white: 0.88))
                }

                VStack(spacing: 8) {
                    Button(action: {
                        confirmRestartClockFromBreak()
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("Yes — Restart Clock")
                        }
                        .font(chatFont(14, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(PokerTheme.primaryGreen)
                        .cornerRadius(12)
                    }

                    HStack(spacing: 8) {
                        Button(action: {
                            extendBreak(byMinutes: 5)
                        }) {
                            Text("+5 Min More")
                                .font(chatFont(13, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(PokerTheme.winGold.opacity(0.16))
                                .cornerRadius(10)
                        }

                        Button(action: {
                            self.showBreakRestartCheckIn = false
                            self.breakEndDate = nil
                            NotificationManager.shared.pauseSession()
                        }) {
                            Text("Stay Paused")
                                .font(chatFont(13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(Color(white: 0.25))
                                .cornerRadius(10)
                        }
                    }
                }
            }
            .padding(14)
            .background(PokerTheme.iMessageIncoming)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isTimeUp ? PokerTheme.winGold.opacity(0.7) : Color.clear, lineWidth: 1.5)
            )

            Spacer()
        }
    }

    // Interactive Question Bubble (asks only for outcome of hand, NO mental state!)
    private func iMessageQuestionBubble(pending: PendingHandMessage) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .leading, spacing: 10) {
                if pendingBatchTotal > 1 {
                    HStack(spacing: 6) {
                        Text("HAND \(pendingBatchIndex) OF \(pendingBatchTotal)")
                            .font(chatFont(10, weight: .black))
                            .foregroundColor(PokerTheme.iMessageBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(PokerTheme.iMessageBlue.opacity(0.18))
                            .cornerRadius(6)

                        if !pendingHandQueue.isEmpty {
                            Text("(\(pendingHandQueue.count) more queued)")
                                .font(chatFont(11))
                                .foregroundColor(Color(white: 0.6))
                        }
                    }
                }

                Text("Outcome for \(pending.tag)?")
                    .font(chatFont(15, weight: .bold))
                    .foregroundColor(.white)

                // Checkbox options
                VStack(spacing: 8) {
                    outcomeCheckboxRow(title: "Won", outcome: .won, pending: pending)
                    outcomeCheckboxRow(title: "Lost", outcome: .lost, pending: pending)
                    outcomeCheckboxRow(title: "Whiffed (gave up postflop)", outcome: .whiffed, pending: pending)
                    outcomeCheckboxRow(title: "Won preflop", outcome: .wonPreflop, pending: pending)
                }

                if pendingBatchTotal > 1 {
                    Button(action: {
                        advancePendingHandQueue()
                    }) {
                        Text("Skip this line")
                            .font(chatFont(12, weight: .semibold))
                            .foregroundColor(Color(white: 0.55))
                            .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(PokerTheme.iMessageIncoming)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            Spacer()
        }
    }

    private func outcomeCheckboxRow(title: String, outcome: HandOutcome, pending: PendingHandMessage) -> some View {
        let isSelected = (pending.selectedOutcome == outcome)
        return Button(action: {
            var updated = pending
            updated.selectedOutcome = outcome
            self.pendingHandMessage = updated
            // Instantly finalize hand: save outcome and tag, then advance to next queued hand!
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                self.finalizeConversationalHand(outcome: outcome)
            }
        }) {
            HStack(spacing: 8) {
                Text(isSelected ? "[✓]" : "[  ]")
                    .font(chatFont(14, weight: .heavy, design: .monospaced))
                    .foregroundColor(isSelected ? PokerTheme.iMessageBlue : Color(white: 0.5))

                Text(title)
                    .font(chatFont(14, weight: isSelected ? .bold : .regular))
                    .foregroundColor(.white)

                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func advancePendingHandQueue() {
        if !pendingHandQueue.isEmpty {
            self.pendingHandMessage = pendingHandQueue.removeFirst()
            self.pendingBatchIndex += 1
        } else {
            self.pendingHandMessage = nil
            self.pendingBatchTotal = 0
            self.pendingBatchIndex = 0
            Task {
                await SupabaseSyncManager.shared.syncSession(session)
            }
        }
    }

    private func finalizeConversationalHand(outcome: HandOutcome) {
        guard let pending = pendingHandMessage else { return }

        let parsed = PokerSpeechParser.parseRawTranscript(pending.tag)
        let extractedPos = PokerSpeechParser.extractHeroPosition(from: pending.tag)
        let extractedCards = PokerSpeechParser.extractPokerCards(from: pending.tag)
        let finalPfr = parsed.pfr || outcome == .wonPreflop
        let finalVpip = finalPfr ? true : parsed.vpip

        let hand = Hand(
            sessionId: session.id,
            tag: pending.tag,
            vpip: finalVpip,
            pfr: finalPfr,
            outcome: outcome,
            createdAt: Date(),
            heroPosition: extractedPos,
            heroCards: extractedCards.isEmpty ? nil : extractedCards
        )
        hand.session = session
        modelContext.insert(hand)
        session.hands.append(hand)
        try? modelContext.save()

        advancePendingHandQueue()
    }

    // Interval Check-in Bubble (Mental state question at the scheduled interval)
    private func iMessageIntervalCheckInBubble(number: Int) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "bell.badge.fill")
                        .foregroundColor(PokerTheme.primaryGreen)
                    Text("Check-in #\(number)")
                        .font(chatFont(15, weight: .bold))
                        .foregroundColor(.white)
                }

                Text("How are you feeling right now? Tap to record mental state:")
                    .font(chatFont(13))
                    .foregroundColor(Color(white: 0.85))

                let states1 = ["Feeling Good", "Focused", "Calm"]
                let states2 = ["Bored", "Tilted", "Fatigued"]

                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(states1, id: \.self) { state in
                            Button(action: {
                                recordIntervalCheckIn(number: number, mentalState: state)
                            }) {
                                Text(state)
                                    .font(chatFont(12, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity)
                                    .background(PokerTheme.primaryGreen)
                                    .cornerRadius(10)
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        ForEach(states2, id: \.self) { state in
                            Button(action: {
                                recordIntervalCheckIn(number: number, mentalState: state)
                            }) {
                                Text(state)
                                    .font(chatFont(12, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity)
                                    .background(PokerTheme.lossRed.opacity(0.85))
                                    .cornerRadius(10)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .background(PokerTheme.iMessageIncoming)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            Spacer()
        }
    }

    private func recordIntervalCheckIn(number: Int, mentalState: String) {
        let checkIn = CheckIn(
            sessionId: session.id,
            number: number,
            scheduledAt: Date(),
            answeredAt: Date(),
            mentalState: mentalState
        )
        checkIn.session = session
        modelContext.insert(checkIn)
        session.checkIns.append(checkIn)
        try? modelContext.save()
        self.pendingIntervalCheckInNumber = nil
        self.lastAutoPromptedInterval = max(self.lastAutoPromptedInterval, number)
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }

    // Authentic multi-line iMessage text field (Return inserts a newline so you can enter multiple hands before tapping Send)
    private var iMessageBottomBar: some View {
        let draftLines = chatDraftText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return VStack(spacing: 4) {
            if draftLines.count > 1 {
                HStack {
                    Text("\(draftLines.count) hands ready — tap ↑ Send to log outcomes one by one")
                        .font(chatFont(11, weight: .semibold))
                        .foregroundColor(PokerTheme.iMessageBlue)
                    Spacer()
                }
                .padding(.horizontal, 16)
            }

            HStack(alignment: .bottom, spacing: 10) {
                Menu {
                    Button(session.status == .active ? "Pause Break" : "Restart Session Clock") {
                        if session.status == .active {
                            startTimedBreak(durationMinutes: nil, userText: "Pause break")
                        } else {
                            confirmRestartClockFromBreak()
                        }
                    }
                    Button("10 Min Break") { startTimedBreak(durationMinutes: 10, userText: "Break for 10") }
                    Button("15 Min Break") { startTimedBreak(durationMinutes: 15, userText: "Break for 15") }
                    Divider()
                    Button("End Session & Cash Out") { showingEndSessionSheet = true }
                    Button("View Full Stats") { showingEndSessionSheet = true }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(Color(white: 0.45))
                        .padding(.bottom, 4)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("iMessage (Return = next hand)", text: $chatDraftText, axis: .vertical)
                        .font(chatFont(15))
                        .foregroundColor(.white)
                        .lineLimit(1...8)
                        .padding(.vertical, 4)

                    Button(action: {
                        handleChatSubmit()
                    }) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(draftLines.isEmpty ? Color(white: 0.28) : PokerTheme.iMessageBlue)
                    }
                    .disabled(draftLines.isEmpty)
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
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Color(white: 0.08))
    }

    private func handleChatSubmit() {
        let lines = chatDraftText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        chatDraftText = ""

        // Single-line command, break detection, or zero-hand shortcut
        if lines.count == 1 {
            let text = lines[0]
            let lower = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,!? "))

            // Check if returning from a break -> always check in before restarting clock
            if session.status == .paused && (lower == "back" || lower == "im back" || lower == "i'm back" || lower == "returned" || lower == "ready") {
                self.showBreakRestartCheckIn = true
                chatStatusEntries.append(
                    ChatStatusEntry(
                        userText: text,
                        botReply: "Welcome back! Tap 'Yes — Restart Clock' below when you're seated and ready."
                    )
                )
                return
            } else if lower == "resume" || lower == "play" || lower == "restart" || lower == "restart clock" {
                if session.status == .paused {
                    confirmRestartClockFromBreak()
                }
                return
            } else if let breakIntent = PokerSpeechParser.parseBreakIntent(from: text) {
                startTimedBreak(durationMinutes: breakIntent.durationMinutes, userText: text)
                return
            } else if lower == "end" || lower == "cashout" || lower == "done" {
                showingEndSessionSheet = true
                return
            } else if lower == "checkin" || lower == "check in" || lower == "check-in" || lower == "mental" {
                self.pendingIntervalCheckInNumber = session.completedCheckInsCount + 1
                return
            } else if PokerSpeechParser.isNoHandsResponse(text) {
                if let dueNum = pendingIntervalCheckInNumber ?? dueCheckInNumber {
                    self.pendingIntervalCheckInNumber = dueNum
                    chatStatusEntries.append(
                        ChatStatusEntry(
                            userText: text,
                            botReply: "✓ Recorded 0 hands VPIP'd this interval. Tap your mood below to complete Check-in #\(dueNum)."
                        )
                    )
                } else {
                    chatStatusEntries.append(
                        ChatStatusEntry(
                            userText: text,
                            botReply: "✓ Logged 0 hands VPIP'd this interval (card dead / folded all). VPIP % stays accurate."
                        )
                    )
                }
                return
            }
        }

        // Queue one or more hand lines so outcomes are asked sequentially after Send
        let handLines = lines.filter { !PokerSpeechParser.isNoHandsResponse($0) }
        guard !handLines.isEmpty else { return }

        let newPending = handLines.map { PendingHandMessage(tag: $0, selectedOutcome: nil) }

        if self.pendingHandMessage == nil {
            self.pendingBatchTotal = newPending.count
            self.pendingBatchIndex = 1
            self.pendingHandMessage = newPending[0]
            self.pendingHandQueue = Array(newPending.dropFirst())
        } else {
            self.pendingBatchTotal += newPending.count
            self.pendingHandQueue.append(contentsOf: newPending)
        }
    }

    // MARK: - THEME 3: STEALTH APPLE NOTES VIEW
    private var appleNotesView: some View {
        ZStack {
            PokerTheme.notesBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                appleNotesHeaderBar

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(session.dateFormatted) Notes")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundColor(.white)

                            Text("\(formatFullDate(session.date)) • \(session.venue) \(session.game)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Color(white: 0.55))

                            Text("• \(session.elapsedFormatted) • \(session.handsCount) hands • \(session.wonCount)W / \(session.lostCount)L / \(session.whiffedCount)Whiff • Net: $\(Int(session.net))")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(PokerTheme.notesYellow)
                                .padding(.top, 4)
                        }
                        .padding(.top, 8)

                        Divider().background(Color(white: 0.25))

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
                    Text("End Session")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.red)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.18))
                        .cornerRadius(8)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PokerTheme.notesCardBackground)
    }

    private var appleNotesBottomBar: some View {
        HStack {
            Button(action: {
                openMoodCheckIn(number: dueCheckInNumber ?? (session.completedCheckInsCount + 1))
            }) {
                HStack(spacing: 4) {
                    if dueCheckInNumber != nil {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 12))
                            .foregroundColor(PokerTheme.notesYellow)
                    }
                    Text("\(session.handsCount) Notes • Check-in \(nextCheckInRemainingFormatted)")
                        .font(.system(size: 12, weight: dueCheckInNumber != nil ? .bold : .regular))
                        .foregroundColor(dueCheckInNumber != nil ? PokerTheme.notesYellow : Color(white: 0.5))
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: {
                self.isCheckInSheetIntervalMode = false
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

            if currentTheme == .iMessage {
                Section("Stealth Chat Text Size") {
                    ForEach([(1.0, "Standard (100%)"), (1.2, "Large (120%)"), (1.4, "Extra Large (140%)"), (1.6, "Jumbo (160%)")], id: \.0) { opt in
                        Button(action: {
                            stealthChatFontScale = opt.0
                        }) {
                            HStack {
                                Text(opt.1)
                                if abs(stealthChatFontScale - opt.0) < 0.05 {
                                    Image(systemName: "checkmark")
                                }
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
            if session.status == .paused {
                HStack(spacing: 10) {
                    Image(systemName: "pause.circle.fill")
                        .foregroundColor(PokerTheme.winGold)
                        .font(.system(size: 20, weight: .bold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SESSION PAUSED (ON BREAK)")
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(PokerTheme.winGold)
                        Text("Timer and check-in notifications are paused")
                            .font(.system(size: 11))
                            .foregroundColor(PokerTheme.textSecondary)
                    }
                    Spacer()
                    Button(action: {
                        togglePauseResume()
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("Resume Play")
                                .font(.system(size: 12, weight: .black))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(PokerTheme.winGold)
                        .cornerRadius(8)
                    }
                }
                .padding(12)
                .background(PokerTheme.winGold.opacity(0.12))
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 1)
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("\(session.venue) \(session.game)")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundColor(PokerTheme.textPrimary)

                HStack(spacing: 6) {
                    Text(session.dateFormatted)
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text("Started \(session.startTimeFormatted)")
                        .foregroundColor(PokerTheme.textSecondary)
                    Text("•")
                        .foregroundColor(PokerTheme.textMuted)
                    Text(session.status == .active ? "Live Session" : "Paused Break")
                        .foregroundColor(session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold)
                }
                .font(.system(size: 14, weight: .medium))
            }

            HStack(spacing: 16) {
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

                Button(action: {
                    openMoodCheckIn(number: dueCheckInNumber ?? (session.completedCheckInsCount + 1))
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: dueCheckInNumber != nil ? "bell.badge.fill" : "stopwatch")
                            .font(.system(size: 18))
                            .foregroundColor(dueCheckInNumber != nil ? PokerTheme.winGold : PokerTheme.primaryGreen)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Next check-in")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(PokerTheme.textMuted)
                            Text(nextCheckInRemainingFormatted)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(dueCheckInNumber != nil ? PokerTheme.winGold : (session.status == .active ? PokerTheme.primaryGreen : PokerTheme.winGold))
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: {
                    togglePauseResume()
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: session.status == .active ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(session.status == .active ? "Take Break" : "Resume")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(session.status == .active ? PokerTheme.winGold : .black)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(session.status == .active ? PokerTheme.subCardBackground : PokerTheme.winGold)
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 1)
                    )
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
                Button(action: {
                    showingHandsDetailSheet = true
                }) {
                    HStack(spacing: 4) {
                        Text("View & Edit Hands (\(session.hands.count))")
                            .font(.system(size: 11, weight: .bold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                }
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
            self.breakEndDate = nil
            self.breakDurationMinutes = nil
            self.showBreakRestartCheckIn = false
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

    private var footerCaption: some View {
        Text(session.checkInIntervalMinutes > 0
             ? "Check-ins every \(session.checkInIntervalMinutes) min • Buy-in $\(Int(session.buyIn))"
             : "Check-ins: None (Manual chat) • Buy-in $\(Int(session.buyIn))")
            .font(.system(size: 12))
            .foregroundColor(PokerTheme.textMuted)
            .padding(.top, 4)
    }
}
