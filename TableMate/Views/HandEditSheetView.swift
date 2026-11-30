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
    @State private var vpip: Bool = true
    @State private var pfr: Bool = false
    @State private var showingVoiceDictation: Bool = false

    private let positions = ["UTG", "UTG+1", "MP", "LJ", "HJ", "CO", "BTN", "SB", "BB"]

    public init(session: Session, handToEdit: Hand? = nil) {
        self.session = session
        self.handToEdit = handToEdit
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                // TableMate Basic Signature Dark Felt Gradient
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                Form {
                    // Voice Dictate Quick Button Section
                    Section {
                        Button(action: {
                            showingVoiceDictation = true
                        }) {
                            HStack(spacing: 10) {
                                Image(systemName: "mic.fill")
                                    .foregroundColor(PokerTheme.winGold)
                                    .font(.system(size: 15, weight: .bold))
                                Text("Dictate with Voice (Auto Clean Up)")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(PokerTheme.textPrimary)
                                Spacer()
                                Image(systemName: "wand.and.stars")
                                    .foregroundColor(PokerTheme.winGold)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Headline & Outcome") {
                        TextField("e.g. Check-raise on turn takes $74 pot", text: $headline)
                            .foregroundColor(PokerTheme.textPrimary)

                        Picker("Outcome", selection: $outcome) {
                            ForEach(HandOutcome.allCases, id: \.self) { o in
                                Text(o.title).tag(o)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack {
                            Text("Total Pot ($)")
                                .font(.system(size: 14))
                                .foregroundColor(PokerTheme.textSecondary)
                            Spacer()
                            TextField("0", text: $potSizeText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(PokerTheme.primaryGreen)
                                .font(.system(size: 16, weight: .bold))
                        }

                        HStack {
                            Text("Profit / Loss ($)")
                                .font(.system(size: 14))
                                .foregroundColor(PokerTheme.textSecondary)
                            Spacer()
                            TextField("+74 or -135", text: $profitLossText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(PokerTheme.winGold)
                                .font(.system(size: 16, weight: .bold))
                        }
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Hero Cards & Positions") {
                        HStack {
                            Text("Hero Position")
                                .foregroundColor(PokerTheme.textSecondary)
                            Spacer()
                            Picker("", selection: $heroPosition) {
                                ForEach(positions, id: \.self) { pos in
                                    Text(pos).tag(pos)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(PokerTheme.primaryGreen)
                        }

                        HStack {
                            Text("Villain Position")
                                .foregroundColor(PokerTheme.textSecondary)
                            Spacer()
                            Picker("", selection: $villainPosition) {
                                ForEach(positions, id: \.self) { pos in
                                    Text(pos).tag(pos)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(PokerTheme.winGold)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Hero Cards")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(PokerTheme.textSecondary)

                            HStack(spacing: 8) {
                                TextField("e.g. 5♣ 4♦ or AKs", text: $heroCards)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(PokerTheme.textPrimary)

                                // Quick suit inserters
                                ForEach(["♠", "♥", "♦", "♣"], id: \.self) { suit in
                                    Button(action: {
                                        heroCards += suit
                                    }) {
                                        Text(suit)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(suit == "♥" || suit == "♦" ? PokerTheme.lossRed : .white)
                                            .frame(width: 32, height: 32)
                                            .background(PokerTheme.subCardBackground)
                                            .cornerRadius(6)
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PokerTheme.cardBorder, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack {
                            Text("Effective Stacks")
                                .foregroundColor(PokerTheme.textSecondary)
                                .font(.system(size: 14))
                            Spacer()
                            TextField("e.g. $200", text: $effectiveStacksText)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(PokerTheme.textPrimary)
                        }
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Preflop Statistics") {
                        Toggle("VPIP (Voluntarily Put $ in Pot)", isOn: $vpip)
                            .tint(PokerTheme.primaryGreen)
                            .onChange(of: vpip) { _, newVal in
                                if !newVal { pfr = false }
                            }

                        Toggle("PFR (Pre-Flop Raise)", isOn: $pfr)
                            .tint(PokerTheme.winGold)
                            .onChange(of: pfr) { _, newVal in
                                if newVal { vpip = true }
                            }
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Villains") {
                        TextField("e.g. UTG – Stack $250 (raised $7 preflop, bet flop...)", text: $villainsDetail, axis: .vertical)
                            .foregroundColor(PokerTheme.textPrimary)
                            .lineLimit(2...5)
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Street by Street Action") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PREFLOP:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                            TextField("e.g. UTG raises to $7 / Hero calls $7", text: $preflopAction, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...4)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("FLOP:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                            TextField("e.g. Flop – Q♦ 6♠ 7♣\nUTG bets $10 / Hero calls $10", text: $flopAction, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...5)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("TURN:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                            TextField("e.g. Turn – K♦\nUTG bets $15 / Hero check-raises to $75", text: $turnAction, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...5)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("RIVER:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.winGold)
                            TextField("e.g. River – Not reached (hand ends on turn)", text: $riverAction, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...4)
                        }
                    }
                    .listRowBackground(PokerTheme.cardBackground)

                    Section("Result & Notes") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("RESULT:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.primaryGreen)
                            TextField("e.g. Hero check-raises to $75 and takes down $74 pot", text: $handResult, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...4)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("NOTES:")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(PokerTheme.textSecondary)
                            TextField("Key tells, reads, or review points", text: $handNotes, axis: .vertical)
                                .foregroundColor(PokerTheme.textPrimary)
                                .lineLimit(2...4)
                        }
                    }
                    .listRowBackground(PokerTheme.cardBackground)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(handToEdit == nil ? "Add Hand Details" : "Edit Hand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(PokerTheme.cardBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.textSecondary)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveHand()
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .fontWeight(.bold)
                }
            }
            .sheet(isPresented: $showingVoiceDictation) {
                VoiceHandDictationSheet(session: session) { parsed in
                    applyParsedHand(parsed)
                }
            }
            .onAppear {
                loadExistingData()
            }
        }
    }

    private func applyParsedHand(_ parsed: PokerSpeechParser.ParsedPokerHand) {
        headline = parsed.headline
        heroPosition = parsed.heroPosition
        villainPosition = parsed.villainPosition
        heroCards = parsed.heroCards
        outcome = parsed.outcome
        vpip = parsed.vpip
        pfr = parsed.pfr
        if let pot = parsed.potSize {
            potSizeText = "\(Int(pot))"
        }
        if let pl = parsed.profitLoss {
            profitLossText = pl >= 0 ? "+\(Int(pl))" : "\(Int(pl))"
        }
        effectiveStacksText = parsed.effectiveStacks
        villainsDetail = parsed.villainsDetail
        preflopAction = parsed.preflopAction
        flopAction = parsed.flopAction
        turnAction = parsed.turnAction
        riverAction = parsed.riverAction
        handResult = parsed.handResult
        handNotes = parsed.handNotes
    }

    private func loadExistingData() {
        guard let h = handToEdit else { return }

        headline = h.headline ?? h.tag
        heroPosition = h.heroPosition ?? "BB"
        villainPosition = h.villainPosition ?? "UTG"
        heroCards = h.heroCards ?? ""
        outcome = h.outcome ?? .won
        vpip = h.vpip
        pfr = h.pfr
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
            hand.vpip = vpip
            hand.pfr = pfr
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
                vpip: vpip,
                pfr: pfr,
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
        Task {
            await SupabaseSyncManager.shared.syncSession(session)
        }
    }
}
