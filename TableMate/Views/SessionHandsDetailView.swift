import SwiftUI
import SwiftData
import UIKit

public struct SessionHandsDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session

    @State private var expandedHandIds: Set<UUID> = []
    @State private var handToEdit: Hand?
    @State private var showingAddHandSheet: Bool = false
    @State private var showingVoiceDictationSheet: Bool = false
    @State private var handToDelete: Hand?
    @State private var showingDeleteAlert: Bool = false
    @State private var copiedToastMessage: String? = nil
    @State private var filterOutcome: HandOutcome? = nil
    @State private var searchText: String = ""

    private var filteredHands: [Hand] {
        var list = session.hands.sorted(by: { $0.createdAt > $1.createdAt })
        if let filter = filterOutcome {
            list = list.filter { $0.outcome == filter }
        }
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.displayTitle.lowercased().contains(q) ||
                $0.tag.lowercased().contains(q) ||
                ($0.heroCards?.lowercased().contains(q) ?? false) ||
                ($0.heroPosition?.lowercased().contains(q) ?? false) ||
                ($0.handNotes?.lowercased().contains(q) ?? false)
            }
        }
        return list
    }

    public init(session: Session) {
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                // TableMate Basic Signature Dark Felt Gradient
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Filter bar (dark felt themed)
                    filterBar
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(PokerTheme.cardBackground.opacity(0.85))

                    // Voice Dictate Quick Banner
                    voiceDictateBanner
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    // Hands List
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if filteredHands.isEmpty {
                                emptyStateView
                            } else {
                                ForEach(filteredHands) { hand in
                                    handCardView(hand: hand)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }

                // Copied to clipboard Toast
                if let msg = copiedToastMessage {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(PokerTheme.primaryGreen)
                            Text(msg)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24)
                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(radius: 10)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .navigationTitle("Hands Played (\(session.handsCount))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(PokerTheme.cardBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .searchable(text: $searchText, prompt: "Search hands, cards, positions")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .fontWeight(.bold)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button(action: {
                            showingVoiceDictationSheet = true
                        }) {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                        }

                        Button(action: {
                            showingAddHandSheet = true
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                Text("Add Hand")
                            }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(PokerTheme.primaryGreen)
                        }
                    }
                }
            }
            .sheet(item: $handToEdit) { hand in
                HandEditSheetView(session: session, handToEdit: hand)
            }
            .sheet(isPresented: $showingAddHandSheet) {
                HandEditSheetView(session: session, handToEdit: nil)
            }
            .sheet(isPresented: $showingVoiceDictationSheet) {
                VoiceHandDictationSheet(session: session) { parsed in
                    let newHand = Hand(
                        sessionId: session.id,
                        tag: parsed.headline,
                        vpip: parsed.vpip,
                        pfr: parsed.pfr,
                        outcome: parsed.outcome,
                        createdAt: Date(),
                        heroPosition: parsed.heroPosition,
                        villainPosition: parsed.villainPosition,
                        heroCards: parsed.heroCards,
                        headline: parsed.headline,
                        potSize: parsed.potSize,
                        profitLoss: parsed.profitLoss,
                        effectiveStacks: parsed.effectiveStacks,
                        villainsDetail: parsed.villainsDetail,
                        preflopAction: parsed.preflopAction,
                        flopAction: parsed.flopAction,
                        turnAction: parsed.turnAction,
                        riverAction: parsed.riverAction,
                        handResult: parsed.handResult,
                        handNotes: parsed.handNotes
                    )
                    newHand.session = session
                    modelContext.insert(newHand)
                    session.hands.append(newHand)
                    try? modelContext.save()
                    expandedHandIds.insert(newHand.id)
                }
            }
            .alert("Delete Hand?", isPresented: $showingDeleteAlert) {
                Button("Delete", role: .destructive) {
                    if let hand = handToDelete {
                        deleteHand(hand)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete this hand record?")
            }
            .onAppear {
                if let first = session.hands.first, expandedHandIds.isEmpty {
                    expandedHandIds.insert(first.id)
                }
            }
        }
    }

    // MARK: - Voice Dictate Quick Banner
    private var voiceDictateBanner: some View {
        Button(action: {
            showingVoiceDictationSheet = true
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(PokerTheme.winGold.opacity(0.18))
                        .frame(width: 36, height: 36)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(PokerTheme.winGold)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Talk to Log Hand")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                    Text("Speak the hand naturally — Table Mate cleans it up into streets")
                        .font(.system(size: 11))
                        .foregroundColor(PokerTheme.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(PokerTheme.textMuted)
            }
            .padding(12)
            .background(PokerTheme.cardBackground)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Filter Bar
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(title: "All (\(session.handsCount))", outcome: nil)
                filterPill(title: "Won (\(session.wonCount))", outcome: .won)
                filterPill(title: "Lost (\(session.lostCount))", outcome: .lost)
                filterPill(title: "Whiffed (\(session.whiffedCount))", outcome: .whiffed)
                filterPill(title: "Won Preflop (\(session.wonPreflopCount))", outcome: .wonPreflop)
            }
        }
    }

    private func filterPill(title: String, outcome: HandOutcome?) -> some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.2)) {
                filterOutcome = outcome
            }
        }) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(filterOutcome == outcome ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                .foregroundColor(filterOutcome == outcome ? .black : PokerTheme.textSecondary)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(PokerTheme.cardBorder, lineWidth: filterOutcome == outcome ? 0 : 1)
                )
        }
    }

    // MARK: - Hand Card View (TableMate Dark Casino Felt Theme)
    private func handCardView(hand: Hand) -> some View {
        let isExpanded = expandedHandIds.contains(hand.id)

        return VStack(alignment: .leading, spacing: 0) {
            // Header Row (Clickable to toggle expansion)
            Button(action: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    if isExpanded {
                        expandedHandIds.remove(hand.id)
                    } else {
                        expandedHandIds.insert(hand.id)
                    }
                }
            }) {
                VStack(alignment: .leading, spacing: 6) {
                    // Line 1: Title & Date
                    HStack(alignment: .top) {
                        Text(styledPokerText(hand.displayTitle))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(PokerTheme.textPrimary)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 8)

                        Text(hand.formattedDate)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(PokerTheme.textMuted)
                    }

                    // Line 2: Subtitle & Cards
                    HStack(alignment: .center) {
                        Text(hand.displaySubtitle.isEmpty ? "\(session.game) · Live Cash (\(session.venue))" : hand.displaySubtitle)
                            .font(.system(size: 11))
                            .foregroundColor(PokerTheme.textSecondary)
                            .lineLimit(1)

                        Spacer()

                        if let cards = hand.heroCards, !cards.isEmpty {
                            Text(styledPokerText(cards))
                                .font(.system(size: 12, weight: .bold))
                        }

                        if hand.effectivePfr {
                            Text("PFR")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(PokerTheme.winGold)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(PokerTheme.winGold.opacity(0.18))
                                .cornerRadius(4)
                        } else if hand.effectiveVpip {
                            Text("VPIP")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(PokerTheme.primaryGreen)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(PokerTheme.primaryGreen.opacity(0.18))
                                .cornerRadius(4)
                        }
                    }
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Expanded Hand Details (Dark Felt Styling)
            if isExpanded {
                Divider()
                    .background(PokerTheme.cardBorder)

                VStack(alignment: .leading, spacing: 12) {
                    // Stakes & Venue
                    HStack {
                        Text("\(session.game) – Live Cash (\(session.venue))")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(PokerTheme.textPrimary)
                        Spacer()
                    }

                    // Position / Cards / Stack
                    let pos = hand.heroPosition ?? "Hero"
                    let cards = hand.heroCards ?? "Cards Unknown"
                    let stack = hand.effectiveStacks ?? "Stack Unknown"
                    HStack(spacing: 4) {
                        Text(pos).foregroundColor(PokerTheme.textPrimary)
                        Text("/").foregroundColor(PokerTheme.textMuted)
                        Text(styledPokerText(cards))
                        Text("/").foregroundColor(PokerTheme.textMuted)
                        Text(stack).foregroundColor(PokerTheme.textSecondary)
                    }
                    .font(.system(size: 13, weight: .semibold))

                    // VILLAINS
                    if let villains = hand.villainsDetail, !villains.isEmpty {
                        handDetailSection(title: "VILLAINS:", content: villains)
                    }

                    // PREFLOP
                    if let preflop = hand.preflopAction, !preflop.isEmpty {
                        handDetailSection(title: "PREFLOP:", content: preflop)
                    }

                    // FLOP
                    if let flop = hand.flopAction, !flop.isEmpty {
                        handDetailSection(title: "FLOP:", content: flop)
                    }

                    // TURN
                    if let turn = hand.turnAction, !turn.isEmpty {
                        handDetailSection(title: "TURN:", content: turn)
                    }

                    // RIVER
                    if let river = hand.riverAction, !river.isEmpty {
                        handDetailSection(title: "RIVER:", content: river)
                    }

                    // Total Pot
                    if let pot = hand.potSize {
                        HStack(spacing: 6) {
                            Text("Total Pot:")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(PokerTheme.textSecondary)
                            Text("$\(Int(pot))")
                                .font(.system(size: 14, weight: .heavy))
                                .foregroundColor(PokerTheme.primaryGreen)
                            if let pl = hand.profitLoss {
                                Text("(\(pl >= 0 ? "+$\(Int(pl))" : "-$\(Int(abs(pl)))"))")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(pl >= 0 ? PokerTheme.primaryGreen : PokerTheme.lossRed)
                            }
                        }
                    }

                    // RESULT
                    if let result = hand.handResult, !result.isEmpty {
                        handDetailSection(title: "RESULT:", content: result)
                    }

                    // NOTES
                    if let notes = hand.handNotes, !notes.isEmpty {
                        handDetailSection(title: "NOTES:", content: notes)
                    }

                    // If hand has no street details yet (quick logged)
                    if hand.villainsDetail == nil && hand.preflopAction == nil && hand.flopAction == nil {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Outcome: \(hand.outcome?.title ?? "Recorded")")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(PokerTheme.textSecondary)
                            Text("Tap 'Edit' below or use 'Talk to Log Hand' to add full board, action, and villains.")
                                .font(.system(size: 11))
                                .foregroundColor(PokerTheme.textMuted)
                        }
                        .padding(.vertical, 4)
                    }

                    // Action Buttons (TableMate Dark Theme: Copy, Edit, Delete)
                    HStack(spacing: 10) {
                        Button(action: {
                            copyHandToClipboard(hand)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11))
                                Text("Copy as text")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundColor(PokerTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(PokerTheme.subCardBackground)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
                            )
                        }

                        Button(action: {
                            handToEdit = hand
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11))
                                Text("Edit")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundColor(PokerTheme.primaryGreen)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(PokerTheme.subCardBackground)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
                            )
                        }

                        Button(action: {
                            handToDelete = hand
                            showingDeleteAlert = true
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                Text("Delete")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundColor(PokerTheme.lossRed)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(PokerTheme.subCardBackground)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(PokerTheme.cardBorder, lineWidth: 1)
                            )
                        }

                        Spacer()
                    }
                    .padding(.top, 4)
                }
                .padding(14)
                .background(PokerTheme.feltGreenDeep)
            }
        }
        .background(PokerTheme.cardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isExpanded ? PokerTheme.primaryGreen.opacity(0.8) : PokerTheme.cardBorder, lineWidth: isExpanded ? 1.5 : 1)
        )
    }

    private func handDetailSection(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.winGold)

            Text(styledPokerText(content))
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(PokerTheme.textPrimary)
                .lineSpacing(3)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "suit.club.fill")
                .font(.system(size: 40))
                .foregroundColor(PokerTheme.cardBorder)
            Text("No hands recorded yet")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(PokerTheme.textPrimary)
            Text("Tap '+ Add Hand' or 'Talk to Log Hand' above to record hand details.")
                .font(.system(size: 13))
                .foregroundColor(PokerTheme.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    // MARK: - Clipboard & Delete Helpers
    private func copyHandToClipboard(_ hand: Hand) {
        UIPasteboard.general.string = hand.exportAsText
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        withAnimation {
            copiedToastMessage = "Hand copied to clipboard"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation {
                copiedToastMessage = nil
            }
        }
    }

    private func deleteHand(_ hand: Hand) {
        if let idx = session.hands.firstIndex(where: { $0.id == hand.id }) {
            session.hands.remove(at: idx)
        }
        modelContext.delete(hand)
        try? modelContext.save()
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }

    // MARK: - Styled Poker Cards (Red for ♥/♦, Crisp White for ♠/♣)
    private func styledPokerText(_ raw: String) -> AttributedString {
        var attr = AttributedString(raw)

        // Color hearts & diamonds in vibrant poker red
        for suit in ["♥", "♦"] {
            var searchRange = attr.startIndex..<attr.endIndex
            while let range = attr[searchRange].range(of: suit) {
                attr[range].foregroundColor = UIColor(red: 1.0, green: 0.30, blue: 0.30, alpha: 1.0)
                attr[range].font = .system(size: 13, weight: .bold)
                searchRange = range.upperBound..<attr.endIndex
            }
        }

        // Color spades & clubs in clean white
        for suit in ["♠", "♣"] {
            var searchRange = attr.startIndex..<attr.endIndex
            while let range = attr[searchRange].range(of: suit) {
                attr[range].foregroundColor = UIColor.white
                attr[range].font = .system(size: 13, weight: .bold)
                searchRange = range.upperBound..<attr.endIndex
            }
        }

        return attr
    }
}
