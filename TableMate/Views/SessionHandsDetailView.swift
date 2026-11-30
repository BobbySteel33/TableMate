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
                // Background matching poker paper / hand history analysis aesthetic
                Color(red: 0.96, green: 0.95, blue: 0.92)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Filter bar
                    filterBar
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color(red: 0.93, green: 0.91, blue: 0.88))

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
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                    }
                }

                // Copied to clipboard Toast
                if let msg = copiedToastMessage {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text(msg)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.black.opacity(0.88))
                        .cornerRadius(24)
                        .shadow(radius: 8)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .navigationTitle("Hands Played (\(session.handsCount))")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search hands, cards, positions")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(Color(red: 0.15, green: 0.45, blue: 0.25))
                    .fontWeight(.bold)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        showingAddHandSheet = true
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                            Text("Add Hand")
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(red: 0.15, green: 0.45, blue: 0.25))
                    }
                }
            }
            .sheet(item: $handToEdit) { hand in
                HandEditSheetView(session: session, handToEdit: hand)
            }
            .sheet(isPresented: $showingAddHandSheet) {
                HandEditSheetView(session: session, handToEdit: nil)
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
                // Auto-expand the first hand if there is one
                if let first = session.hands.first, expandedHandIds.isEmpty {
                    expandedHandIds.insert(first.id)
                }
            }
        }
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
                .background(filterOutcome == outcome ? Color(red: 0.18, green: 0.42, blue: 0.22) : Color.white)
                .foregroundColor(filterOutcome == outcome ? .white : Color(red: 0.25, green: 0.22, blue: 0.18))
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.gray.opacity(0.3), lineWidth: filterOutcome == outcome ? 0 : 1)
                )
        }
    }

    // MARK: - Hand Card View (Matching Screenshot Exact Look)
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
                            .foregroundColor(Color(red: 0.12, green: 0.11, blue: 0.10))
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 8)

                        Text(hand.formattedDate)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color(red: 0.45, green: 0.42, blue: 0.38))
                    }

                    // Line 2: Subtitle & Cards
                    HStack(alignment: .center) {
                        Text(hand.displaySubtitle.isEmpty ? "\(session.game) - Live Cash (\(session.venue))" : hand.displaySubtitle)
                            .font(.system(size: 11))
                            .foregroundColor(Color(red: 0.45, green: 0.42, blue: 0.38))
                            .lineLimit(1)

                        Spacer()

                        if let cards = hand.heroCards, !cards.isEmpty {
                            Text(styledPokerText(cards))
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Expanded Hand Details (Exact layout from Screenshot 1)
            if isExpanded {
                Divider()
                    .background(Color(red: 0.85, green: 0.82, blue: 0.77))

                VStack(alignment: .leading, spacing: 12) {
                    // Stakes & Venue
                    Text("\(session.game) – Live Cash (\(session.venue))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(red: 0.15, green: 0.13, blue: 0.12))

                    // Position / Cards / Stack
                    let pos = hand.heroPosition ?? "Hero"
                    let cards = hand.heroCards ?? "Cards Unknown"
                    let stack = hand.effectiveStacks ?? "Stack Unknown"
                    HStack(spacing: 4) {
                        Text(pos)
                        Text("/")
                        Text(styledPokerText(cards))
                        Text("/")
                        Text(stack)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(red: 0.22, green: 0.20, blue: 0.18))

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
                        HStack(spacing: 4) {
                            Text("Total Pot:")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(red: 0.15, green: 0.13, blue: 0.12))
                            Text("$\(Int(pot))")
                                .font(.system(size: 13, weight: .heavy))
                                .foregroundColor(Color(red: 0.18, green: 0.42, blue: 0.22))
                            if let pl = hand.profitLoss {
                                Text("(\(pl >= 0 ? "+$\(Int(pl))" : "-$\(Int(abs(pl)))"))")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(pl >= 0 ? Color(red: 0.18, green: 0.42, blue: 0.22) : Color(red: 0.75, green: 0.15, blue: 0.15))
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

                    // If hand has no details yet (quick logged)
                    if hand.villainsDetail == nil && hand.preflopAction == nil && hand.flopAction == nil {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Outcome: \(hand.outcome?.title ?? "Recorded")")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(red: 0.45, green: 0.42, blue: 0.38))
                            Text("Tap 'Edit' below to add board cards, villain details, and street-by-street action.")
                                .font(.system(size: 11))
                                .foregroundColor(Color(red: 0.55, green: 0.52, blue: 0.48))
                        }
                        .padding(.vertical, 4)
                    }

                    // Action Buttons (Matching Screenshot: Copy as text, Edit, Delete)
                    HStack(spacing: 10) {
                        Button(action: {
                            copyHandToClipboard(hand)
                        }) {
                            Text("Copy as text")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(red: 0.25, green: 0.22, blue: 0.18))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(red: 0.94, green: 0.93, blue: 0.90))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                                )
                        }

                        Button(action: {
                            handToEdit = hand
                        }) {
                            Text("Edit")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(red: 0.25, green: 0.22, blue: 0.18))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(Color(red: 0.94, green: 0.93, blue: 0.90))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                                )
                        }

                        Button(action: {
                            handToDelete = hand
                            showingDeleteAlert = true
                        }) {
                            Text("Delete")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(red: 0.8, green: 0.18, blue: 0.18))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(red: 0.94, green: 0.93, blue: 0.90))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                                )
                        }

                        Spacer()
                    }
                    .padding(.top, 4)
                }
                .padding(14)
                .background(Color(red: 0.99, green: 0.98, blue: 0.97))
            }
        }
        .background(Color(red: 0.99, green: 0.98, blue: 0.97))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isExpanded ? Color(red: 0.20, green: 0.45, blue: 0.85) : Color(red: 0.88, green: 0.85, blue: 0.80), lineWidth: isExpanded ? 1.5 : 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 3, x: 0, y: 1)
    }

    private func handDetailSection(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .black))
                .foregroundColor(Color(red: 0.60, green: 0.48, blue: 0.32))

            Text(styledPokerText(content))
                .font(.system(size: 13, weight: .regular, design: .default))
                .foregroundColor(Color(red: 0.18, green: 0.16, blue: 0.14))
                .lineSpacing(3)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "suit.club.fill")
                .font(.system(size: 40))
                .foregroundColor(Color.gray.opacity(0.4))
            Text("No hands recorded yet")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color(red: 0.35, green: 0.32, blue: 0.28))
            Text("Tap '+ Add Hand' in the top right to log hand details.")
                .font(.system(size: 13))
                .foregroundColor(Color.gray)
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
    }

    // MARK: - Styled Poker Cards (Red for ♥/♦, Black for ♠/♣)
    private func styledPokerText(_ raw: String) -> AttributedString {
        var attr = AttributedString(raw)

        // Color hearts & diamonds in vibrant red
        for suit in ["♥", "♦"] {
            var searchRange = attr.startIndex..<attr.endIndex
            while let range = attr[searchRange].range(of: suit) {
                attr[range].foregroundColor = UIColor(red: 0.78, green: 0.12, blue: 0.12, alpha: 1.0)
                attr[range].font = .system(size: 13, weight: .bold)
                searchRange = range.upperBound..<attr.endIndex
            }
        }

        // Color spades & clubs in solid dark charcoal
        for suit in ["♠", "♣"] {
            var searchRange = attr.startIndex..<attr.endIndex
            while let range = attr[searchRange].range(of: suit) {
                attr[range].foregroundColor = UIColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1.0)
                attr[range].font = .system(size: 13, weight: .bold)
                searchRange = range.upperBound..<attr.endIndex
            }
        }

        return attr
    }
}
