import SwiftUI
import SwiftData
import Speech

public struct VoiceHandDictationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var speechParser = PokerSpeechParser.shared

    public var session: Session
    public var onApply: (PokerSpeechParser.ParsedPokerHand) -> Void

    @State private var hasStarted: Bool = false
    @State private var parsedPreview: PokerSpeechParser.ParsedPokerHand? = nil
    @State private var pulseScale: CGFloat = 1.0
    @State private var permissionDenied: Bool = false

    public init(session: Session, onApply: @escaping (PokerSpeechParser.ParsedPokerHand) -> Void) {
        self.session = session
        self.onApply = onApply
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // Header Guidance
                        VStack(spacing: 6) {
                            Text("Speak Your Hand")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(PokerTheme.textPrimary)

                            Text("Speak naturally: position, cards, bets, and streets.\nTable Mate cleans it up into structured hand history.")
                                .font(.system(size: 13))
                                .foregroundColor(PokerTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }
                        .padding(.top, 10)

                        // Pulsing Mic Button
                        micRecordingButton
                            .padding(.vertical, 14)

                        // Live Speech Transcript Box
                        transcriptBox

                        // Cleaned-Up Parsed Hand Preview Card
                        if let parsed = parsedPreview {
                            cleanedUpPreviewCard(parsed: parsed)
                        }

                        // Sample prompt helper
                        if !speechParser.isRecording && parsedPreview == nil {
                            samplePromptHelper
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 36)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(PokerTheme.cardBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        speechParser.stopRecording()
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.textSecondary)
                }

                if let parsed = parsedPreview {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save Hand") {
                            onApply(parsed)
                            dismiss()
                        }
                        .foregroundColor(PokerTheme.primaryGreen)
                        .fontWeight(.bold)
                    }
                }
            }
            .onDisappear {
                speechParser.stopRecording()
            }
        }
    }

    // MARK: - Mic Recording Button
    private var micRecordingButton: some View {
        VStack(spacing: 12) {
            Button(action: {
                toggleRecording()
            }) {
                ZStack {
                    if speechParser.isRecording {
                        Circle()
                            .stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 8)
                            .frame(width: 104, height: 104)
                            .scaleEffect(pulseScale)
                            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulseScale)
                    }

                    Circle()
                        .fill(speechParser.isRecording ? PokerTheme.lossRed : PokerTheme.primaryGreen)
                        .frame(width: 80, height: 80)
                        .shadow(color: (speechParser.isRecording ? PokerTheme.lossRed : PokerTheme.primaryGreen).opacity(0.4), radius: 10)

                    Image(systemName: speechParser.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(speechParser.isRecording ? .white : .black)
                }
            }
            .buttonStyle(.plain)

            Text(speechParser.isRecording ? "Listening... Tap to Stop & Clean Up" : "Tap to Speak Hand")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(speechParser.isRecording ? PokerTheme.winGold : PokerTheme.textSecondary)
        }
    }

    // MARK: - Live Transcript Box
    private var transcriptBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(speechParser.isRecording ? PokerTheme.winGold : PokerTheme.cardBorder)
                    .frame(width: 8, height: 8)
                Text(speechParser.isRecording ? "LIVE TRANSCRIPT" : "TRANSCRIPTION")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                Spacer()
            }

            Text(speechParser.liveTranscript.isEmpty ? "Tap the mic and describe the hand..." : speechParser.liveTranscript)
                .font(.system(size: 15))
                .foregroundColor(speechParser.liveTranscript.isEmpty ? PokerTheme.textMuted : PokerTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(10)
        }
        .pokerCard(padding: 14, cornerRadius: 14)
    }

    // MARK: - Cleaned-Up Parsed Hand Preview Card
    private func cleanedUpPreviewCard(parsed: PokerSpeechParser.ParsedPokerHand) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "wand.and.stars")
                    .foregroundColor(PokerTheme.winGold)
                Text("CLEANED UP HAND")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.winGold)
                Spacer()
                Text(parsed.outcome.title)
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(parsed.outcome == .won || parsed.outcome == .wonPreflop ? PokerTheme.primaryGreen : PokerTheme.lossRed)
                    .foregroundColor(parsed.outcome == .won ? .black : .white)
                    .cornerRadius(8)
            }

            // Headline
            Text(parsed.headline)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(PokerTheme.textPrimary)

            // Cards & Position
            HStack(spacing: 8) {
                Text(parsed.heroPosition)
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(PokerTheme.subCardBackground)
                    .foregroundColor(PokerTheme.winGold)
                    .cornerRadius(6)

                Text(parsed.heroCards)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)

                if let pot = parsed.potSize {
                    Spacer()
                    Text("Pot: $\(Int(pot))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                }
            }

            // VPIP & PFR Indicators
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: parsed.vpip ? "checkmark.circle.fill" : "xmark.circle")
                    Text("VPIP")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(parsed.vpip ? PokerTheme.primaryGreen : PokerTheme.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(6)

                HStack(spacing: 4) {
                    Image(systemName: parsed.pfr ? "bolt.fill" : "circle")
                    Text(parsed.pfr ? "PFR (Raise)" : "No PFR (Call/Limp)")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(parsed.pfr ? PokerTheme.winGold : PokerTheme.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(6)
            }

            Divider().background(PokerTheme.cardBorder)

            // Street Previews
            if !parsed.preflopAction.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PREFLOP:")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.winGold)
                    Text(parsed.preflopAction)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textPrimary)
                }
            }

            if !parsed.flopAction.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FLOP:")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.winGold)
                    Text(parsed.flopAction)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textPrimary)
                }
            }

            if !parsed.turnAction.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TURN:")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(PokerTheme.winGold)
                    Text(parsed.turnAction)
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textPrimary)
                }
            }

            // Apply Button
            Button(action: {
                onApply(parsed)
                dismiss()
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Save Cleaned Up Hand")
                }
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(PokerTheme.primaryGreen)
                .cornerRadius(12)
            }
            .padding(.top, 4)
        }
        .pokerCard(padding: 14, cornerRadius: 16)
    }

    // MARK: - Sample Prompt Helper
    private var samplePromptHelper: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Example Dictation:")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(PokerTheme.winGold)

            Text("\"I'm in the big blind with 5 4 offsuit. UTG raises to 7, button calls, I call. Flop is Queen of diamonds, six of spades, seven of clubs. UTG bets 10, I call. Turn is King of diamonds. UTG bets 15, I check-raise to 75 and take it down.\"")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(PokerTheme.textMuted)
                .padding(10)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(8)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Recording Actions
    private func toggleRecording() {
        if speechParser.isRecording {
            speechParser.stopRecording()
            pulseScale = 1.0
            // Run rule-based poker cleanup parser
            if !speechParser.liveTranscript.isEmpty {
                self.parsedPreview = PokerSpeechParser.parseRawTranscript(speechParser.liveTranscript)
            }
        } else {
            Task {
                let granted = await speechParser.requestPermissions()
                guard granted else {
                    permissionDenied = true
                    return
                }
                do {
                    parsedPreview = nil
                    try speechParser.startRecording()
                    pulseScale = 1.25
                } catch {
                    print("Dictation start error: \(error)")
                }
            }
        }
    }
}
