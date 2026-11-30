import SwiftUI
import SwiftData

public struct SessionPaceAdjustSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable public var session: Session

    @State private var mode: Int = 0 // 0: Rate (hands/hr), 1: Exact total hands
    @State private var selectedHph: Double = 30.0
    @State private var customHphText: String = ""
    @State private var exactHandsText: String = ""

    private let presets: [Double] = [20, 25, 30, 35, 40]

    public init(session: Session) {
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // Current Stats Card
                        VStack(spacing: 12) {
                            HStack {
                                Text("ESTIMATED STATS FOR THIS SESSION")
                                    .font(.system(size: 11, weight: .black))
                                    .foregroundColor(PokerTheme.textMuted)
                                    .tracking(1.0)
                                Spacer()
                            }

                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("HANDS DEALT")
                                        .font(.system(size: 10, weight: .black))
                                        .foregroundColor(PokerTheme.textMuted)
                                    Text("\(previewTotalHandsDealt)")
                                        .font(.system(size: 26, weight: .heavy))
                                        .foregroundColor(PokerTheme.textPrimary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("VPIP")
                                        .font(.system(size: 10, weight: .black))
                                        .foregroundColor(PokerTheme.textMuted)
                                    Text(String(format: "%.1f%%", previewVpipPercentage))
                                        .font(.system(size: 26, weight: .heavy))
                                        .foregroundColor(PokerTheme.primaryGreen)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("PFR")
                                        .font(.system(size: 10, weight: .black))
                                        .foregroundColor(PokerTheme.textMuted)
                                    Text(String(format: "%.1f%%", previewPfrPercentage))
                                        .font(.system(size: 26, weight: .heavy))
                                        .foregroundColor(PokerTheme.winGold)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(12)
                            .background(PokerTheme.subCardBackground)
                            .cornerRadius(12)

                            Text("\(session.handsCount) hands logged by you (\(session.vpipCount) VPIP, \(session.pfrCount) PFR) over \(session.elapsedFormatted).")
                                .font(.system(size: 12))
                                .foregroundColor(PokerTheme.textSecondary)
                        }
                        .pokerCard(padding: 16, cornerRadius: 16)

                        // Mode Picker
                        Picker("Adjustment Mode", selection: $mode) {
                            Text("Hands / Hour Pace").tag(0)
                            Text("Exact Hands Dealt").tag(1)
                        }
                        .pickerStyle(.segmented)

                        if mode == 0 {
                            // Rate mode
                            VStack(alignment: .leading, spacing: 14) {
                                Text("SELECT DEAL PACE (HANDS PER HOUR)")
                                    .font(.system(size: 11, weight: .black))
                                    .foregroundColor(PokerTheme.textMuted)
                                    .tracking(1.0)

                                HStack(spacing: 8) {
                                    ForEach(presets, id: \.self) { rate in
                                        Button(action: {
                                            selectedHph = rate
                                            customHphText = "\(Int(rate))"
                                        }) {
                                            Text("\(Int(rate))")
                                                .font(.system(size: 14, weight: .bold))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(selectedHph == rate ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                                                .foregroundColor(selectedHph == rate ? .black : PokerTheme.textPrimary)
                                                .cornerRadius(10)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .stroke(PokerTheme.cardBorder, lineWidth: selectedHph == rate ? 0 : 1)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                HStack {
                                    Text("Or Custom Pace:")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(PokerTheme.textSecondary)
                                    Spacer()
                                    TextField("30", text: $customHphText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .foregroundColor(PokerTheme.primaryGreen)
                                        .font(.system(size: 16, weight: .bold))
                                        .frame(width: 60)
                                        .padding(8)
                                        .background(PokerTheme.subCardBackground)
                                        .cornerRadius(8)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                                        )
                                        .onChange(of: customHphText) { _, newText in
                                            if let val = Double(newText), val >= 5 && val <= 100 {
                                                selectedHph = val
                                            }
                                        }
                                    Text("hands/hr")
                                        .font(.system(size: 12))
                                        .foregroundColor(PokerTheme.textMuted)
                                }
                            }
                            .pokerCard(padding: 16, cornerRadius: 16)
                        } else {
                            // Exact hands count mode
                            VStack(alignment: .leading, spacing: 14) {
                                Text("EXACT TOTAL HANDS DEALT")
                                    .font(.system(size: 11, weight: .black))
                                    .foregroundColor(PokerTheme.textMuted)
                                    .tracking(1.0)

                                Text("If you tracked exact hands dealt or have table hand counts from the poker room, enter the total number here.")
                                    .font(.system(size: 12))
                                    .foregroundColor(PokerTheme.textSecondary)

                                HStack {
                                    Text("Total Hands Dealt:")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(PokerTheme.textPrimary)
                                    Spacer()
                                    TextField("100", text: $exactHandsText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .foregroundColor(PokerTheme.primaryGreen)
                                        .font(.system(size: 18, weight: .bold))
                                        .frame(width: 80)
                                        .padding(8)
                                        .background(PokerTheme.subCardBackground)
                                        .cornerRadius(8)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                                        )
                                }
                            }
                            .pokerCard(padding: 16, cornerRadius: 16)
                        }

                        // Save Button
                        Button(action: {
                            applyChanges()
                            dismiss()
                        }) {
                            Text("Update Session Pace")
                                .font(.system(size: 16, weight: .heavy))
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(PokerTheme.primaryGreen)
                                .cornerRadius(14)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Adjust Deal Pace")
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
            }
            .onAppear {
                if let manual = session.manualHandsDealt {
                    mode = 1
                    exactHandsText = "\(manual)"
                } else {
                    mode = 0
                    selectedHph = session.effectiveHandsPerHour
                    customHphText = "\(Int(selectedHph))"
                }
            }
        }
    }

    private var previewTotalHandsDealt: Int {
        if mode == 1, let exact = Int(exactHandsText), exact > 0 {
            return max(session.handsCount, exact)
        }
        let hours = session.elapsedSeconds / 3600.0
        let calculated = Int(round(hours * selectedHph))
        return max(max(session.handsCount, 1), calculated)
    }

    private var previewVpipPercentage: Double {
        guard previewTotalHandsDealt > 0 else { return 0.0 }
        return min(100.0, (Double(session.vpipCount) / Double(previewTotalHandsDealt)) * 100.0)
    }

    private var previewPfrPercentage: Double {
        guard previewTotalHandsDealt > 0 else { return 0.0 }
        return min(100.0, (Double(session.pfrCount) / Double(previewTotalHandsDealt)) * 100.0)
    }

    private func applyChanges() {
        if mode == 1, let exact = Int(exactHandsText), exact > 0 {
            session.manualHandsDealt = exact
            session.handsPerHour = nil
        } else {
            session.manualHandsDealt = nil
            session.handsPerHour = selectedHph
        }
        try? modelContext.save()
    }
}
