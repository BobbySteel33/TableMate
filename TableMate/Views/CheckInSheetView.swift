import SwiftUI
import SwiftData

public struct CheckInSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session
    public var checkInNumber: Int
    public var isIntervalCheckIn: Bool

    // Hand inputs
    @State private var vpip: Bool = true
    @State private var pfr: Bool = false
    @State private var selectedOutcome: HandOutcome? = nil
    @State private var isSplitPot: Bool = false
    @State private var handTag: String = ""
    @State private var selectedMentalState: String? = nil
    @State private var noHandsPlayedThisInterval: Bool = false

    private let mentalStates = [
        "Feeling Good", "Focused / Sharp", "Patient / Calm",
        "Bored / Restless", "Tilted / Frustrated", "Fatigued / Tired"
    ]

    public init(session: Session, checkInNumber: Int, isIntervalCheckIn: Bool = true) {
        self.session = session
        self.checkInNumber = checkInNumber
        self.isIntervalCheckIn = isIntervalCheckIn
    }

    private var currentTimeFormatted: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: Date())
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // Header Bar
                        headerBar

                        // Title & Subtitle
                        titleSection

                        // If this is an interval check-in, mental state is the primary required question!
                        if isIntervalCheckIn {
                            mentalStateSection

                            // Toggle if player folded every hand without entering pot
                            noHandsToggle
                        }

                        if !isIntervalCheckIn || !noHandsPlayedThisInterval {
                            // Section: Hands
                            handSection

                            // Outcome 2x2 Grid (Big tap targets)
                            outcomeGrid

                            // Hand Tag Input & Quick Picks
                            handTagSection
                        }

                        // Save Button
                        saveButton

                        // Footer Note
                        footerNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationBarHidden(true)
        }
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        HStack {
            Button(action: {
                dismiss()
            }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
            }

            Spacer()

            HStack(spacing: 8) {
                ChipIconView(size: 24, monogram: "TM")
                Text("Table Mate")
                    .font(.system(size: 19, weight: .bold, design: .serif))
                    .foregroundColor(PokerTheme.textPrimary)
            }

            Spacer()

            Image(systemName: "bell.fill")
                .font(.system(size: 18))
                .foregroundColor(PokerTheme.primaryGreen)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Title Section
    private var titleSection: some View {
        VStack(spacing: 8) {
            Text(isIntervalCheckIn ? "Check-in \(checkInNumber)" : "Log Hand")
                .font(.system(size: 34, weight: .heavy))
                .foregroundColor(PokerTheme.textPrimary)

            Text(isIntervalCheckIn ? "\(currentTimeFormatted) • \(session.elapsedFormatted) in • \(session.game) Session" : "\(currentTimeFormatted) • \(session.venue) • \(session.game)")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(PokerTheme.textSecondary)

            if isIntervalCheckIn {
                HStack(spacing: 6) {
                    Circle()
                        .fill(PokerTheme.primaryGreen)
                        .frame(width: 7, height: 7)
                    Text(session.checkInIntervalMinutes > 0 ? "Live check-in • every \(session.checkInIntervalMinutes) min" : "Manual check-in • alerts off")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(PokerTheme.primaryGreen.opacity(0.12))
                .cornerRadius(12)
            }
        }
    }

    // MARK: - No Hands Folded Out Option
    private var noHandsToggle: some View {
        Button(action: {
            noHandsPlayedThisInterval.toggle()
        }) {
            HStack {
                Image(systemName: noHandsPlayedThisInterval ? "checkmark.square.fill" : "square")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(noHandsPlayedThisInterval ? PokerTheme.primaryGreen : PokerTheme.textMuted)

                Text("Folded all hands / no VPIP this interval")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)

                Spacer()
            }
            .padding(12)
            .background(PokerTheme.cardBackground)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Hand Questions (VPIP & PFR)
    private var handSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Hands since the last check-in")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                Text("What happened? Select the outcome for each hand you played.")
                    .font(.system(size: 13))
                    .foregroundColor(PokerTheme.textSecondary)
            }

            // VPIP & PFR Toggles
            HStack(spacing: 12) {
                // Did you VPIP?
                VStack(alignment: .leading, spacing: 6) {
                    Text("Did you VPIP?")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.textMuted)

                    HStack(spacing: 0) {
                        Button("Yes") {
                            vpip = true
                        }
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(vpip ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                        .foregroundColor(vpip ? .black : PokerTheme.textSecondary)

                        Button("No") {
                            vpip = false
                            pfr = false
                        }
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(!vpip ? PokerTheme.whiffedGrey : PokerTheme.subCardBackground)
                        .foregroundColor(!vpip ? .white : PokerTheme.textSecondary)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .frame(maxWidth: .infinity)

                // Did you raise preflop?
                VStack(alignment: .leading, spacing: 6) {
                    Text("Raise preflop (PFR)?")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.textMuted)

                    HStack(spacing: 0) {
                        Button("Yes") {
                            pfr = true
                            vpip = true
                        }
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(pfr ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                        .foregroundColor(pfr ? .black : PokerTheme.textSecondary)

                        Button("No") {
                            pfr = false
                        }
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(!pfr ? PokerTheme.cardBackground : PokerTheme.subCardBackground)
                        .foregroundColor(!pfr ? PokerTheme.textPrimary : PokerTheme.textSecondary)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .pokerCard(padding: 14, cornerRadius: 16)
    }

    // MARK: - Outcome 2x2 Grid (Matching Mockup 2 exactly)
    private var outcomeGrid: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // WON button
                Button(action: {
                    selectedOutcome = .won
                    isSplitPot = false
                }) {
                    HStack(spacing: 12) {
                        ChipIconView(size: 32, monogram: "↑", chipColor: PokerTheme.winGold)
                        Text("Won")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(selectedOutcome == .won && !isSplitPot ? Color(red: 22/255, green: 130/255, blue: 60/255) : PokerTheme.cardBackground)
                    .cornerRadius(18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(selectedOutcome == .won && !isSplitPot ? PokerTheme.primaryGreen : PokerTheme.cardBorder, lineWidth: 2)
                    )
                }

                // LOST button
                Button(action: {
                    selectedOutcome = .lost
                    isSplitPot = false
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(.white)
                        Text("Lost")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(selectedOutcome == .lost && !isSplitPot ? Color(red: 160/255, green: 40/255, blue: 45/255) : PokerTheme.cardBackground)
                    .cornerRadius(18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(selectedOutcome == .lost && !isSplitPot ? PokerTheme.lossRed : PokerTheme.cardBorder, lineWidth: 2)
                    )
                }
            }

            HStack(spacing: 12) {
                // WHIFFED button
                Button(action: {
                    selectedOutcome = .whiffed
                    isSplitPot = false
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: "multiply.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(PokerTheme.textSecondary)
                        Text("Whiffed")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(selectedOutcome == .whiffed && !isSplitPot ? Color(red: 50/255, green: 60/255, blue: 55/255) : PokerTheme.cardBackground)
                    .cornerRadius(18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(selectedOutcome == .whiffed && !isSplitPot ? Color.white.opacity(0.8) : PokerTheme.cardBorder, lineWidth: 2)
                    )
                }

                // WON PREFLOP button
                Button(action: {
                    selectedOutcome = .wonPreflop
                    isSplitPot = false
                }) {
                    HStack(spacing: 10) {
                        Image(systemName: "suit.spade.fill")
                            .font(.system(size: 26))
                            .foregroundColor(PokerTheme.primaryGreen)
                        Text("Won preflop")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(selectedOutcome == .wonPreflop && !isSplitPot ? Color(red: 15/255, green: 105/255, blue: 95/255) : PokerTheme.cardBackground)
                    .cornerRadius(18)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(selectedOutcome == .wonPreflop && !isSplitPot ? Color(red: 20/255, green: 184/255, blue: 166/255) : PokerTheme.cardBorder, lineWidth: 2)
                    )
                }
            }

            // Split pot toggle option ("Split pot" is recorded as a hand tag with no outcome)
            Button(action: {
                isSplitPot.toggle()
                if isSplitPot {
                    selectedOutcome = nil
                    handTag = "Split pot"
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: isSplitPot ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(isSplitPot ? PokerTheme.winGold : PokerTheme.textMuted)
                    Text("Split pot (no single winner)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isSplitPot ? PokerTheme.winGold : PokerTheme.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSplitPot ? PokerTheme.winGold.opacity(0.12) : PokerTheme.cardBackground.opacity(0.6))
                .cornerRadius(10)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Hand Tag Section
    private var handTagSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hand notes (optional)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)

                Spacer()

                if !handTag.isEmpty {
                    Button("Clear") {
                        handTag = ""
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)
                }
            }

            HStack(spacing: 10) {
                TextField("Type hand notes, or '0' / 'none' if folded all...", text: $handTag)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(PokerTheme.textPrimary)
                    .autocorrectionDisabled()

                if !handTag.isEmpty {
                    Button(action: { handTag = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(PokerTheme.textMuted)
                    }
                } else {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18))
                        .foregroundColor(PokerTheme.textSecondary)
                }
            }
            .padding(14)
            .background(Color(red: 16/255, green: 30/255, blue: 22/255))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(PokerSpeechParser.isNoHandsResponse(handTag) ? PokerTheme.primaryGreen.opacity(0.6) : PokerTheme.cardBorder, lineWidth: 1)
            )

            if PokerSpeechParser.isNoHandsResponse(handTag) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                    Text("Recognized as 0 hands VPIP'd this interval (no hand will be logged)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Mental State Section
    private var mentalStateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("How are you feeling right now?")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)

                    if selectedMentalState == nil {
                        Text("• Required")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PokerTheme.winGold)
                    }
                }

                Text("Tap your current mental state to check in:")
                    .font(.system(size: 12))
                    .foregroundColor(PokerTheme.textSecondary)
            }

            // 2 rows of 3 pill buttons
            let row1 = ["Feeling Good", "Focused / Sharp", "Patient / Calm"]
            let row2 = ["Bored / Restless", "Tilted / Frustrated", "Fatigued / Tired"]

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(row1, id: \.self) { state in
                        mentalStatePill(title: state)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(row2, id: \.self) { state in
                        mentalStatePill(title: state)
                    }
                }
            }
        }
    }

    private func mentalStatePill(title: String) -> some View {
        let isSelected = (selectedMentalState == title)
        let isPositive = (title == "Feeling Good" || title == "Focused / Sharp" || title == "Patient / Calm")

        return Button(action: {
            selectedMentalState = title
        }) {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(
                isSelected ? (isPositive ? PokerTheme.primaryGreen : PokerTheme.lossRed.opacity(0.85)) : PokerTheme.subCardBackground
            )
            .foregroundColor(isSelected ? (isPositive ? .black : .white) : PokerTheme.textSecondary)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.white.opacity(0.6) : PokerTheme.cardBorder, lineWidth: isSelected ? 1.5 : 1)
            )
        }
    }

    // MARK: - Save Button
    private var saveButton: some View {
        let isDisabled: Bool = {
            if isIntervalCheckIn {
                return selectedMentalState == nil
            } else {
                return selectedOutcome == nil && handTag.trimmingCharacters(in: .whitespaces).isEmpty
            }
        }()

        return Button(action: {
            saveCheckIn()
        }) {
            HStack(spacing: 8) {
                Image(systemName: isDisabled ? "circle" : "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                Text(isIntervalCheckIn ? (selectedMentalState == nil ? "Select Mental State Above" : "Save Check-in") : "Save Hand")
                    .font(.system(size: 17, weight: .heavy))
            }
            .foregroundColor(isDisabled ? PokerTheme.textMuted : .black)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(isDisabled ? PokerTheme.subCardBackground : PokerTheme.primaryGreen)
            .cornerRadius(16)
            .shadow(color: isDisabled ? Color.clear : PokerTheme.primaryGreen.opacity(0.35), radius: 8, x: 0, y: 4)
        }
        .disabled(isDisabled)
        .padding(.top, 4)
    }

    private func saveCheckIn() {
        let trimmed = handTag.trimmingCharacters(in: .whitespaces)
        let typedNoHands = PokerSpeechParser.isNoHandsResponse(trimmed)
        let parsedTag = trimmed.isEmpty ? nil : PokerSpeechParser.parseRawTranscript(trimmed)
        let detectedPos = trimmed.isEmpty ? nil : PokerSpeechParser.extractHeroPosition(from: trimmed)
        let detectedCardsStr = trimmed.isEmpty ? "" : PokerSpeechParser.extractPokerCards(from: trimmed)
        let detectedCards: String? = detectedCardsStr.isEmpty ? nil : detectedCardsStr
        let resolvedPfr = pfr || (parsedTag?.pfr ?? false) || selectedOutcome == .wonPreflop
        let resolvedVpip = resolvedPfr ? true : vpip

        if !isIntervalCheckIn {
            // If player typed "0", "none", "nothing", etc., treat as 0 hands played without creating a hand
            if typedNoHands {
                dismiss()
                return
            }
            // Pure hand logging between intervals: no check-in, no mental state!
            let finalTag = trimmed.isEmpty ? "Hand #\(session.hands.count + 1)" : trimmed
            let hand = Hand(
                sessionId: session.id,
                tag: isSplitPot ? "Split pot — \(finalTag)" : finalTag,
                vpip: resolvedVpip,
                pfr: resolvedPfr,
                outcome: isSplitPot ? nil : selectedOutcome,
                isSplit: isSplitPot,
                createdAt: Date(),
                heroPosition: detectedPos,
                heroCards: detectedCards
            )
            hand.session = session
            modelContext.insert(hand)
            session.hands.append(hand)
            try? modelContext.save()
            Task {
                await SupabaseSyncManager.shared.syncSession(session)
            }
            dismiss()
            return
        }

        // Interval Check-In Mode (Requires player's chosen mental state)
        guard let mentalState = selectedMentalState else { return }

        let checkIn = CheckIn(
            sessionId: session.id,
            number: checkInNumber,
            scheduledAt: Date(),
            answeredAt: Date(),
            mentalState: mentalState
        )
        checkIn.session = session
        modelContext.insert(checkIn)
        session.checkIns.append(checkIn)

        let hasHandInput = !typedNoHands && ((selectedOutcome != nil) || isSplitPot || !trimmed.isEmpty)

        if !noHandsPlayedThisInterval && hasHandInput {
            let finalTag = trimmed.isEmpty ? "Hand #\(session.hands.count + 1)" : trimmed
            let hand = Hand(
                sessionId: session.id,
                checkInId: checkIn.id,
                tag: isSplitPot ? "Split pot — \(finalTag)" : finalTag,
                vpip: resolvedVpip,
                pfr: resolvedPfr,
                outcome: isSplitPot ? nil : selectedOutcome,
                isSplit: isSplitPot,
                createdAt: Date(),
                heroPosition: detectedPos,
                heroCards: detectedCards
            )
            hand.session = session
            hand.checkIn = checkIn
            modelContext.insert(hand)
            session.hands.append(hand)
        }

        try? modelContext.save()
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
        dismiss()
    }

    // MARK: - Footer Note (Matching Mockup 2)
    private var footerNote: some View {
        Text(session.checkInIntervalMinutes > 0
             ? "Next check-in in \(session.checkInIntervalMinutes)m • Session time \(session.elapsedFormatted)"
             : "Manual mode (alerts off) • Session time \(session.elapsedFormatted)")
            .font(.system(size: 11))
            .foregroundColor(PokerTheme.textMuted)
    }
}
