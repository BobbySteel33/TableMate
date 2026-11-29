import SwiftUI
import SwiftData

public struct CheckInSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session
    public var checkInNumber: Int

    // Hand inputs
    @State private var vpip: Bool = true
    @State private var pfr: Bool = false
    @State private var selectedOutcome: HandOutcome? = .won
    @State private var isSplitPot: Bool = false
    @State private var handTag: String = "KK 3-bet SB"
    @State private var selectedMentalState: String = "Feeling Good"
    @State private var noHandsPlayedThisInterval: Bool = false

    // Quick tag suggestions for fast 1-tap entry at the table
    private let quickTags = [
        "KK 3-bet SB", "87s CO pot", "54o bluff", "AA 3-bet",
        "AKs 4-bet shove", "Flopped set", "Missed draw", "Blind vs Blind"
    ]

    private let mentalStates = [
        "Feeling Good", "Focused / Sharp", "Patient / Calm",
        "Bored / Restless", "Tilted / Frustrated", "Fatigued / Tired"
    ]

    public init(session: Session, checkInNumber: Int) {
        self.session = session
        self.checkInNumber = checkInNumber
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

                        // Check-in Title & Subtitle (Matching Mockup 2)
                        titleSection

                        // Toggle if player folded every hand without entering pot
                        noHandsToggle

                        if !noHandsPlayedThisInterval {
                            // Section: Hands since last check-in
                            handSection

                            // Outcome 2x2 Grid (Big tap targets)
                            outcomeGrid

                            // Hand Tag Input & Quick Picks
                            handTagSection
                        }

                        // Mental State Section (Tap one)
                        mentalStateSection

                        // Save Check-in Button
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

    // MARK: - Title Section (Matching Mockup 2)
    private var titleSection: some View {
        VStack(spacing: 8) {
            Text("Check-in \(checkInNumber)")
                .font(.system(size: 34, weight: .heavy))
                .foregroundColor(PokerTheme.textPrimary)

            Text("\(currentTimeFormatted) • \(session.elapsedFormatted) in • \(session.game) Session")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(PokerTheme.textSecondary)

            HStack(spacing: 6) {
                Circle()
                    .fill(PokerTheme.primaryGreen)
                    .frame(width: 7, height: 7)
                Text("Live check-in • every \(session.checkInIntervalMinutes) min")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(PokerTheme.primaryGreen)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(PokerTheme.primaryGreen.opacity(0.12))
            .cornerRadius(12)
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

    // MARK: - Hand Tag Section (Matching Mockup 2)
    private var handTagSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hand tag")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(PokerTheme.textPrimary)

            HStack(spacing: 10) {
                TextField("e.g. KK 3-bet SB", text: $handTag)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(PokerTheme.textPrimary)

                Image(systemName: "square.and.pencil")
                    .font(.system(size: 18))
                    .foregroundColor(PokerTheme.textSecondary)
            }
            .padding(14)
            .background(Color(red: 16/255, green: 30/255, blue: 22/255))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
            )

            // Quick-pick pills for fast table typing
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickTags, id: \.self) { tag in
                        Button(tag) {
                            handTag = tag
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(handTag == tag ? PokerTheme.primaryGreen.opacity(0.25) : PokerTheme.cardBackground)
                        .foregroundColor(handTag == tag ? PokerTheme.primaryGreen : PokerTheme.textSecondary)
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    // MARK: - Mental State Section (Matching Mockup 2)
    private var mentalStateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Mental state")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
                Text("How are you feeling right now? Tap to select.")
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
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(
                    isSelected ? (isPositive ? PokerTheme.primaryGreen : PokerTheme.lossRed.opacity(0.8)) : PokerTheme.subCardBackground
                )
                .foregroundColor(isSelected ? (isPositive ? .black : .white) : PokerTheme.textSecondary)
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(isSelected ? Color.white.opacity(0.4) : PokerTheme.cardBorder, lineWidth: 1)
                )
        }
    }

    // MARK: - Save Button
    private var saveButton: some View {
        Button(action: {
            saveCheckIn()
        }) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                Text("Save Check-in")
                    .font(.system(size: 17, weight: .heavy))
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(PokerTheme.primaryGreen)
            .cornerRadius(16)
            .shadow(color: PokerTheme.primaryGreen.opacity(0.35), radius: 8, x: 0, y: 4)
        }
        .padding(.top, 4)
    }

    private func saveCheckIn() {
        let checkIn = CheckIn(
            sessionId: session.id,
            number: checkInNumber,
            scheduledAt: Date(),
            answeredAt: Date(),
            mentalState: selectedMentalState
        )
        checkIn.session = session
        modelContext.insert(checkIn)
        session.checkIns.append(checkIn)

        if !noHandsPlayedThisInterval {
            let hand = Hand(
                sessionId: session.id,
                checkInId: checkIn.id,
                tag: isSplitPot ? "Split pot — \(handTag)" : handTag,
                vpip: vpip,
                pfr: pfr,
                outcome: isSplitPot ? nil : selectedOutcome,
                isSplit: isSplitPot,
                createdAt: Date()
            )
            hand.session = session
            hand.checkIn = checkIn
            modelContext.insert(hand)
            session.hands.append(hand)
        }

        try? modelContext.save()
        dismiss()
    }

    // MARK: - Footer Note (Matching Mockup 2)
    private var footerNote: some View {
        Text("Next check-in in \(session.checkInIntervalMinutes)m • Session time \(session.elapsedFormatted)")
            .font(.system(size: 11))
            .foregroundColor(PokerTheme.textMuted)
    }
}
