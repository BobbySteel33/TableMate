import SwiftUI
import SwiftData
import Speech

public struct VoiceHandDictationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var speechParser = PokerSpeechParser.shared

    public var session: Session
    public var onApply: (PokerSpeechParser.ParsedPokerHand) -> Void

    @State private var hasStarted: Bool = false
    @State private var editableTranscript: String = ""
    @State private var parsedPreview: PokerSpeechParser.ParsedPokerHand? = nil
    @State private var usedGeminiAI: Bool = false
    @State private var isParsingWithGemini: Bool = false
    @State private var geminiNotice: String? = nil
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
                        VStack(spacing: 8) {
                            Text("Speak Your Hand")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(PokerTheme.textPrimary)

                            // Gemini AI Status Badge
                            HStack(spacing: 6) {
                                Image(systemName: PokerSpeechParser.isGeminiConfigured ? "sparkles" : "waveform")
                                    .font(.system(size: 11, weight: .bold))
                                Text(PokerSpeechParser.isGeminiConfigured ? "Powered by Gemini AI (\(PokerSpeechParser.geminiModel))" : "Offline Parser • Add Gemini API Key in Settings")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundColor(PokerSpeechParser.isGeminiConfigured ? PokerTheme.primaryGreen : PokerTheme.winGold)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background((PokerSpeechParser.isGeminiConfigured ? PokerTheme.primaryGreen : PokerTheme.winGold).opacity(0.14))
                            .cornerRadius(12)

                            Text("Speak naturally or edit the text below: position, cards, bets, and streets.")
                                .font(.system(size: 13))
                                .foregroundColor(PokerTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }
                        .padding(.top, 10)

                        // Pulsing Mic Button
                        micRecordingButton
                            .padding(.vertical, 10)

                        // Live / Editable Speech Transcript Box
                        transcriptBox

                        // Gemini Loading Banner
                        if isParsingWithGemini {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .tint(PokerTheme.winGold)
                                Text("Gemini is structuring your hand...")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(PokerTheme.winGold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(PokerTheme.cardBackground)
                            .cornerRadius(14)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 1))
                        }

                        if let notice = geminiNotice {
                            Text(notice)
                                .font(.system(size: 11))
                                .foregroundColor(PokerTheme.winGold)
                                .multilineTextAlignment(.center)
                        }

                        // Cleaned-Up Parsed Hand Preview Card
                        if let parsed = parsedPreview {
                            cleanedUpPreviewCard(parsed: parsed)
                        }

                        // Sample prompt helper
                        if !speechParser.isRecording && parsedPreview == nil && !isParsingWithGemini {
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
            .onChange(of: speechParser.liveTranscript) { _, newText in
                if speechParser.isRecording {
                    editableTranscript = newText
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

    // MARK: - Live & Editable Transcript Box
    private var transcriptBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(speechParser.isRecording ? PokerTheme.winGold : PokerTheme.cardBorder)
                    .frame(width: 8, height: 8)
                Text(speechParser.isRecording ? "LIVE TRANSCRIPT" : "TRANSCRIPT (TAP TO EDIT OR TYPE)")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                Spacer()
                if !editableTranscript.isEmpty && !speechParser.isRecording {
                    Button("Clear") {
                        editableTranscript = ""
                        parsedPreview = nil
                        geminiNotice = nil
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(PokerTheme.textMuted)
                }
            }

            TextField("Tap the mic or type/paste your hand note...", text: $editableTranscript, axis: .vertical)
                .font(.system(size: 15))
                .foregroundColor(PokerTheme.textPrimary)
                .lineLimit(3...8)
                .padding(12)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(10)

            if !speechParser.isRecording && !editableTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: {
                    runHandCleanup()
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: PokerSpeechParser.isGeminiConfigured ? "sparkles" : "wand.and.stars")
                            .font(.system(size: 13, weight: .bold))
                        Text(PokerSpeechParser.isGeminiConfigured ? "Clean Up with Gemini AI" : "Clean Up Hand")
                            .font(.system(size: 13, weight: .heavy))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(PokerTheme.winGold)
                    .cornerRadius(10)
                }
                .disabled(isParsingWithGemini)
            }
        }
        .pokerCard(padding: 14, cornerRadius: 14)
    }

    // MARK: - Cleaned-Up Parsed Hand Preview Card
    private func cleanedUpPreviewCard(parsed: PokerSpeechParser.ParsedPokerHand) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: usedGeminiAI ? "sparkles" : "wand.and.stars")
                    .foregroundColor(usedGeminiAI ? PokerTheme.primaryGreen : PokerTheme.winGold)
                Text(usedGeminiAI ? "GEMINI AI CLEANED" : "CLEANED UP HAND")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(usedGeminiAI ? PokerTheme.primaryGreen : PokerTheme.winGold)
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

    // MARK: - Recording & Gemini Cleanup Actions
    private func toggleRecording() {
        if speechParser.isRecording {
            speechParser.stopRecording()
            pulseScale = 1.0
            if !speechParser.liveTranscript.isEmpty {
                editableTranscript = speechParser.liveTranscript
            }
            runHandCleanup()
        } else {
            Task {
                let granted = await speechParser.requestPermissions()
                guard granted else {
                    permissionDenied = true
                    return
                }
                do {
                    parsedPreview = nil
                    geminiNotice = nil
                    usedGeminiAI = false
                    editableTranscript = ""
                    try speechParser.startRecording()
                    pulseScale = 1.25
                } catch {
                    print("Dictation start error: \(error)")
                }
            }
        }
    }

    private func runHandCleanup() {
        let raw = editableTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        if PokerSpeechParser.isGeminiConfigured {
            isParsingWithGemini = true
            geminiNotice = nil
            Task {
                let result = await PokerSpeechParser.parseWithGemini(
                    raw,
                    gameContext: session.game,
                    venueContext: session.venue
                )
                self.isParsingWithGemini = false
                self.parsedPreview = result.hand
                self.usedGeminiAI = result.usedGemini
                if !result.usedGemini, let err = result.errorMessage {
                    self.geminiNotice = "Gemini unavailable (\(err)) — used offline parser."
                }
            }
        } else {
            self.parsedPreview = PokerSpeechParser.parseRawTranscript(raw)
            self.usedGeminiAI = false
        }
    }
}
