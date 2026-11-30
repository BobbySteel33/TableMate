import SwiftUI
import SwiftData

public struct HandEditSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    public var session: Session
    public var handToEdit: Hand?

    // Form fields
    @State private var headline: String = ""
    @State private var heroPosition: String = "BB"
    @State private var villainPosition: String = "UTG"
    @State private var heroCards: String = ""
    @State private var outcome: HandOutcome = .won
    @State private var potSizeText: String = ""
    @State private var profitLossText: String = ""
    @State private var effectiveStacksText: String = ""
    @State private var villainsDetail: String = ""
    @State private var preflopAction: String = ""
    @State private var flopAction: String = ""
    @State private var turnAction: String = ""
    @State private var riverAction: String = ""
    @State private var handResult: String = ""
    @State private var handNotes: String = ""

    private let positions = ["UTG", "UTG+1", "MP", "LJ", "HJ", "CO", "BTN", "SB", "BB"]

    public init(session: Session, handToEdit: Hand? = nil) {
        self.session = session
        self.handToEdit = handToEdit
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.96, green: 0.95, blue: 0.93)
                    .ignoresSafeArea()

                Form {
                    Section("Headline & Outcome") {
                        TextField("e.g. Check-raise on the turn takes $74 pot", text: $headline)

                        Picker("Outcome", selection: $outcome) {
                            ForEach(HandOutcome.allCases, id: \.self) { o in
                                Text(o.title).tag(o)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack {
                            Text("Total Pot ($)")
                                .font(.system(size: 14))
                            Spacer()
                            TextField("0", text: $potSizeText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }

                        HStack {
                            Text("Hero Profit/Loss ($)")
                                .font(.system(size: 14))
                            Spacer()
                            TextField("+74 or -135", text: $profitLossText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                        }
                    }

                    Section("Hero Cards & Positions") {
                        HStack {
                            Text("Hero Position")
                            Spacer()
                            Picker("", selection: $heroPosition) {
                                ForEach(positions, id: \.self) { pos in
                                    Text(pos).tag(pos)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        HStack {
                            Text("Villain Position")
                            Spacer()
                            Picker("", selection: $villainPosition) {
                                ForEach(positions, id: \.self) { pos in
                                    Text(pos).tag(pos)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Hero Cards")
                                .font(.system(size: 13, weight: .semibold))

                            HStack(spacing: 8) {
                                TextField("e.g. 5♣ 4♦ or AKs", text: $heroCards)
                                    .font(.system(size: 16, weight: .bold))

                                // Quick suit inserters
                                ForEach(["♠", "♥", "♦", "♣"], id: \.self) { suit in
                                    Button(action: {
                                        heroCards += suit
                                    }) {
                                        Text(suit)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(suit == "♥" || suit == "♦" ? .red : .primary)
                                            .frame(width: 32, height: 32)
                                            .background(Color.white)
                                            .cornerRadius(6)
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack {
                            Text("Effective Stacks")
                                .font(.system(size: 14))
                            Spacer()
                            TextField("e.g. $200 or 100bb", text: $effectiveStacksText)
                                .multilineTextAlignment(.trailing)
                        }
                    }

                    Section("Villains") {
                        TextField("e.g. UTG - Stack $250 (raised $7 preflop, bet flop...)", text: $villainsDetail, axis: .vertical)
                            .lineLimit(2...5)
                    }

                    Section("Street by Street Action") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PREFLOP:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("e.g. UTG raises to $7 / CO calls / Hero (BB) calls $7", text: $preflopAction, axis: .vertical)
                                .lineLimit(2...4)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("FLOP:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("e.g. Flop ($29) - Q♦ 6♠ 7♣\nUTG bets $10 / Hero calls $10", text: $flopAction, axis: .vertical)
                                .lineLimit(2...5)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("TURN:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("e.g. Turn ($59) - K♦\nUTG bets $15 / Hero check-raises to $75", text: $turnAction, axis: .vertical)
                                .lineLimit(2...5)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("RIVER:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("e.g. River - Not reached (hand ends on turn)", text: $riverAction, axis: .vertical)
                                .lineLimit(2...4)
                        }
                    }

                    Section("Result & Notes") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("RESULT:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("e.g. Hero check-raises to $75 and takes down $74 pot", text: $handResult, axis: .vertical)
                                .lineLimit(2...4)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("NOTES:")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            TextField("Key takeaways, tells, or review points", text: $handNotes, axis: .vertical)
                                .lineLimit(2...4)
                        }
                    }
                }
            }
            .navigationTitle(handToEdit == nil ? "Add Hand Details" : "Edit Hand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveHand()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                loadExistingData()
            }
        }
    }

    private func loadExistingData() {
        guard let h = handToEdit else {
            // Default pre-fill from session
            return
        }

        headline = h.headline ?? h.tag
        heroPosition = h.heroPosition ?? "BB"
        villainPosition = h.villainPosition ?? "UTG"
        heroCards = h.heroCards ?? ""
        outcome = h.outcome ?? .won
        if let pot = h.potSize {
            potSizeText = "\(Int(pot))"
        }
        if let pl = h.profitLoss {
            profitLossText = pl >= 0 ? "+\(Int(pl))" : "\(Int(pl))"
        }
        effectiveStacksText = h.effectiveStacks ?? ""
        villainsDetail = h.villainsDetail ?? ""
        preflopAction = h.preflopAction ?? ""
        flopAction = h.flopAction ?? ""
        turnAction = h.turnAction ?? ""
        riverAction = h.riverAction ?? ""
        handResult = h.handResult ?? ""
        handNotes = h.handNotes ?? ""
    }

    private func saveHand() {
        let pot = Double(potSizeText.replacingOccurrences(of: "$", with: ""))
        let pl = Double(profitLossText.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "+", with: ""))

        if let hand = handToEdit {
            hand.headline = headline.trimmingCharacters(in: .whitespaces)
            if hand.tag.isEmpty {
                hand.tag = headline
            }
            hand.heroPosition = heroPosition
            hand.villainPosition = villainPosition
            hand.heroCards = heroCards.trimmingCharacters(in: .whitespaces)
            hand.outcome = outcome
            hand.potSize = pot
            hand.profitLoss = pl
            hand.effectiveStacks = effectiveStacksText.trimmingCharacters(in: .whitespaces)
            hand.villainsDetail = villainsDetail.trimmingCharacters(in: .whitespaces)
            hand.preflopAction = preflopAction.trimmingCharacters(in: .whitespaces)
            hand.flopAction = flopAction.trimmingCharacters(in: .whitespaces)
            hand.turnAction = turnAction.trimmingCharacters(in: .whitespaces)
            hand.riverAction = riverAction.trimmingCharacters(in: .whitespaces)
            hand.handResult = handResult.trimmingCharacters(in: .whitespaces)
            hand.handNotes = handNotes.trimmingCharacters(in: .whitespaces)
        } else {
            let newHand = Hand(
                sessionId: session.id,
                tag: headline.isEmpty ? "New Hand" : headline,
                vpip: true,
                pfr: false,
                outcome: outcome,
                createdAt: Date(),
                heroPosition: heroPosition,
                villainPosition: villainPosition,
                heroCards: heroCards.trimmingCharacters(in: .whitespaces),
                headline: headline.trimmingCharacters(in: .whitespaces),
                potSize: pot,
                profitLoss: pl,
                effectiveStacks: effectiveStacksText.trimmingCharacters(in: .whitespaces),
                villainsDetail: villainsDetail.trimmingCharacters(in: .whitespaces),
                preflopAction: preflopAction.trimmingCharacters(in: .whitespaces),
                flopAction: flopAction.trimmingCharacters(in: .whitespaces),
                turnAction: turnAction.trimmingCharacters(in: .whitespaces),
                riverAction: riverAction.trimmingCharacters(in: .whitespaces),
                handResult: handResult.trimmingCharacters(in: .whitespaces),
                handNotes: handNotes.trimmingCharacters(in: .whitespaces)
            )
            newHand.session = session
            modelContext.insert(newHand)
            session.hands.append(newHand)
        }

        try? modelContext.save()
    }
}
