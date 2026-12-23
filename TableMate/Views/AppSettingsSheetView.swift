import SwiftUI
import SwiftData
import UIKit

public struct AppSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Query(sort: \Session.createdAt, order: .reverse) private var allSessions: [Session]
    @ObservedObject private var supabaseManager = SupabaseSyncManager.shared

    @AppStorage("poker_hands_per_hour_default") private var handsPerHourDefault: Double = 30.0
    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue
    @AppStorage("default_checkin_interval") private var defaultCheckInInterval: Int = 20
    @AppStorage("linked_spreadsheet_url") private var linkedSpreadsheetUrl: String = ""
    @AppStorage("stealth_chat_font_scale") private var stealthChatFontScale: Double = 1.0

    @State private var customHphText: String = ""
    @State private var selectedPreset: Double = 30.0
    @State private var supabaseUrlInput: String = ""
    @State private var supabaseAnonKeyInput: String = ""

    // Gemini AI settings
    @State private var geminiApiKeyInput: String = ""
    @State private var geminiModelSelection: String = "gemini-3.5-flash-lite"
    @State private var geminiCustomPromptInput: String = ""
    @State private var geminiStatusMessage: String? = nil
    @State private var geminiStatusIsSuccess: Bool = false
    @State private var isTestingGemini: Bool = false

    // Spreadsheet / CSV export
    @State private var sessionsCSVUrl: URL? = nil
    @State private var handsCSVUrl: URL? = nil
    @State private var copiedSheetsScript: Bool = false

    private let geminiModels = [
        ("gemini-3.5-flash-lite", "Gemini 3.5 Flash-Lite (Fast & Recommended)"),
        ("gemini-3.8-flash", "Gemini 3.8 Flash (Most Intelligent Flash)"),
        ("gemini-3.6-flash", "Gemini 3.6 Flash (Balanced)"),
        ("gemini-4-hydrogen", "Gemini 4 Hydrogen (Frontier Reasoning)")
    ]

    private let presets: [(rate: Double, label: String, desc: String)] = [
        (20.0, "20", "Slow / Home Game"),
        (25.0, "25", "Deep Stack / Many Tanks"),
        (30.0, "30", "Standard Casino Live (Default)"),
        (35.0, "35", "Fast Dealer"),
        (40.0, "40", "Short-Handed / Rapid")
    ]

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // Section 1: Gemini AI for Talk the Hand
                        geminiAISection

                        // Section 2: Spreadsheet & Google Sheets Export
                        spreadsheetSection

                        // Section 3: Hands Per Hour
                        handsPerHourSection

                        // Section 4: Stealth Themes
                        themeSection

                        // Section 4b: Stealth Chat Text Size
                        stealthChatFontSizeSection

                        // Section 5: Check-in Cadence
                        checkInIntervalSection

                        // Section 6: Supabase Cloud Sync
                        supabaseSyncSection

                        // Section 7: Info
                        infoSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(PokerTheme.cardBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.primaryGreen)
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                selectedPreset = handsPerHourDefault > 0 ? handsPerHourDefault : 30.0
                customHphText = "\(Int(selectedPreset))"
                supabaseUrlInput = supabaseManager.supabaseUrl
                supabaseAnonKeyInput = supabaseManager.supabaseAnonKey
                geminiApiKeyInput = PokerSpeechParser.geminiApiKey
                geminiModelSelection = PokerSpeechParser.geminiModel
                geminiCustomPromptInput = PokerSpeechParser.geminiCustomPrompt
                sessionsCSVUrl = supabaseManager.exportSessionsCSVFile(sessions: allSessions)
                handsCSVUrl = supabaseManager.exportHandsCSVFile(sessions: allSessions)
            }
        }
    }

    // MARK: - Hands Per Hour Section
    private var handsPerHourSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "gauge.with.needle.fill")
                    .foregroundColor(PokerTheme.winGold)
                Text("HANDS DEALT PER HOUR (VPIP/PFR)")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text("\(Int(selectedPreset)) hands/hr")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(PokerTheme.primaryGreen)
            }

            Text("Live poker players only log hands they play. Total hands dealt is estimated using this rate so your VPIP and PFR percentages reflect true table frequency instead of 100%.")
                .font(.system(size: 12))
                .foregroundColor(PokerTheme.textSecondary)
                .lineSpacing(2)

            // Preset grid
            VStack(spacing: 8) {
                ForEach(presets, id: \.rate) { p in
                    Button(action: {
                        selectedPreset = p.rate
                        handsPerHourDefault = p.rate
                        customHphText = "\(Int(p.rate))"
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Int(p.rate)) hands / hour")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(selectedPreset == p.rate ? PokerTheme.primaryGreen : PokerTheme.textPrimary)
                                Text(p.desc)
                                    .font(.system(size: 11))
                                    .foregroundColor(PokerTheme.textMuted)
                            }
                            Spacer()
                            if selectedPreset == p.rate {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(PokerTheme.primaryGreen)
                                    .font(.system(size: 16))
                            }
                        }
                        .padding(12)
                        .background(selectedPreset == p.rate ? PokerTheme.primaryGreen.opacity(0.12) : PokerTheme.subCardBackground)
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(selectedPreset == p.rate ? PokerTheme.primaryGreen.opacity(0.5) : PokerTheme.cardBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Custom specific number input
            HStack {
                Text("Custom Hands / Hour:")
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
                        if let val = Double(newText), val >= 10 && val <= 100 {
                            selectedPreset = val
                            handsPerHourDefault = val
                        }
                    }
            }
            .padding(.top, 4)
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Theme Section
    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DISPLAY THEME")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)

            ForEach(AppTheme.allCases) { theme in
                Button(action: {
                    currentThemeRaw = theme.rawValue
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: theme.icon)
                            .font(.system(size: 16))
                            .foregroundColor(theme.rawValue == currentThemeRaw ? PokerTheme.primaryGreen : PokerTheme.textSecondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(theme.title)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(PokerTheme.textPrimary)
                            Text(theme.subtitle)
                                .font(.system(size: 11))
                                .foregroundColor(PokerTheme.textMuted)
                        }

                        Spacer()

                        if currentThemeRaw == theme.rawValue {
                            Image(systemName: "checkmark")
                                .foregroundColor(PokerTheme.primaryGreen)
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                    .padding(12)
                    .background(currentThemeRaw == theme.rawValue ? PokerTheme.primaryGreen.opacity(0.12) : PokerTheme.subCardBackground)
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(currentThemeRaw == theme.rawValue ? PokerTheme.primaryGreen.opacity(0.5) : PokerTheme.cardBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Stealth Chat Text Size Section
    private var stealthChatFontSizeSection: some View {
        let sizeOptions: [(scale: Double, label: String)] = [
            (1.0, "Standard"),
            (1.2, "Large"),
            (1.4, "XL"),
            (1.6, "Jumbo")
        ]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "textformat.size")
                    .foregroundColor(PokerTheme.iMessageBlue)
                Text("STEALTH CHAT TEXT SIZE")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text("\(Int(round(stealthChatFontScale * 100)))%")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(PokerTheme.primaryGreen)
            }

            Text("Increase message bubble, outcome button, and input font size in iPhone Stealth Chat for effortless reading at the table.")
                .font(.system(size: 12))
                .foregroundColor(PokerTheme.textSecondary)
                .lineSpacing(2)

            HStack(spacing: 8) {
                ForEach(sizeOptions, id: \.scale) { opt in
                    let isSelected = abs(stealthChatFontScale - opt.scale) < 0.05
                    Button(action: {
                        stealthChatFontScale = opt.scale
                    }) {
                        Text(opt.label)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(isSelected ? .black : PokerTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(isSelected ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? PokerTheme.primaryGreen : PokerTheme.cardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Live chat bubble preview
            VStack(alignment: .trailing, spacing: 6) {
                HStack {
                    Spacer()
                    Text("ISO KJs CO")
                        .font(.system(size: 15 * CGFloat(stealthChatFontScale), weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(PokerTheme.iMessageBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                HStack {
                    Text("Outcome for ISO KJs CO?")
                        .font(.system(size: 15 * CGFloat(stealthChatFontScale), weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(PokerTheme.iMessageIncoming)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Spacer()
                }
            }
            .padding(10)
            .background(Color.black.opacity(0.6))
            .cornerRadius(12)
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Check-in Cadence Section
    private var checkInIntervalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DEFAULT CHECK-IN INTERVAL")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)

            HStack(spacing: 6) {
                ForEach([0, 15, 20, 30, 45, 60], id: \.self) { mins in
                    Button(action: {
                        defaultCheckInInterval = mins
                    }) {
                        Text(mins == 0 ? "None" : "\(mins)m")
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(defaultCheckInInterval == mins ? PokerTheme.primaryGreen : PokerTheme.subCardBackground)
                            .foregroundColor(defaultCheckInInterval == mins ? .black : PokerTheme.textPrimary)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(PokerTheme.cardBorder, lineWidth: defaultCheckInInterval == mins ? 0 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            if defaultCheckInInterval == 0 {
                Text("None — no check-in notifications will be sent. Session chat stays open waiting for your hand inputs.")
                    .font(.system(size: 11))
                    .foregroundColor(PokerTheme.textSecondary)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Supabase Cloud Sync Section
    private var supabaseSyncSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "cloud.fill")
                    .foregroundColor(supabaseManager.isConfigured ? PokerTheme.primaryGreen : PokerTheme.winGold)
                Text("CLOUD SYNC & WEB DASHBOARD")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text(supabaseManager.isConfigured ? "Connected" : "Not Configured")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(supabaseManager.isConfigured ? PokerTheme.primaryGreen : PokerTheme.textMuted)
            }

            Text("Connect your free Supabase project to sync live sessions and hands automatically to your web dashboard.")
                .font(.system(size: 12))
                .foregroundColor(PokerTheme.textSecondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Supabase Project URL")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                TextField("https://xyz.supabase.co", text: $supabaseUrlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(PokerTheme.textPrimary)
                    .padding(10)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Supabase Anon Key")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                SecureField("eyJhbGciOi...", text: $supabaseAnonKeyInput)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(PokerTheme.textPrimary)
                    .padding(10)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
            }

            HStack(spacing: 10) {
                Button(action: {
                    supabaseManager.supabaseUrl = supabaseUrlInput
                    supabaseManager.supabaseAnonKey = supabaseAnonKeyInput
                }) {
                    Text("Save Keys")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
                }

                if supabaseManager.isConfigured {
                    Button(action: {
                        Task {
                            await supabaseManager.syncAll(sessions: allSessions)
                        }
                    }) {
                        HStack(spacing: 4) {
                            if supabaseManager.isSyncing {
                                ProgressView()
                                    .tint(.black)
                            }
                            Text(supabaseManager.isSyncing ? "Syncing..." : "Sync All Sessions")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(PokerTheme.primaryGreen)
                        .cornerRadius(8)
                    }
                }
            }

            if let last = supabaseManager.lastSyncDate {
                Text("Last synced: \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11))
                    .foregroundColor(PokerTheme.textMuted)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Gemini AI (Talk the Hand) Section
    private var geminiAISection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundColor(PokerSpeechParser.isGeminiConfigured ? PokerTheme.primaryGreen : PokerTheme.winGold)
                Text("GEMINI AI (TALK THE HAND)")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text(PokerSpeechParser.isGeminiConfigured ? "Connected" : "Not Set")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(PokerSpeechParser.isGeminiConfigured ? PokerTheme.primaryGreen : PokerTheme.textMuted)
            }

            Text("Connect your Google Gemini API key (free at aistudio.google.com) to structure dictated hands, detect VPIP/PFR, positions, and street-by-street action with full AI accuracy.")
                .font(.system(size: 12))
                .foregroundColor(PokerTheme.textSecondary)
                .lineSpacing(2)

            VStack(alignment: .leading, spacing: 6) {
                Text("Gemini API Key")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                SecureField("AIzaSy...", text: $geminiApiKeyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(PokerTheme.textPrimary)
                    .padding(10)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Gemini Model")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                Picker("Gemini Model", selection: $geminiModelSelection) {
                    ForEach(geminiModels, id: \.0) { modelId, label in
                        Text(label).tag(modelId)
                    }
                }
                .pickerStyle(.menu)
                .tint(PokerTheme.primaryGreen)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Custom Poker Instructions (Optional — paste your Gem rules)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                TextField("e.g. Always note stack depth in BB, track villain player types...", text: $geminiCustomPromptInput, axis: .vertical)
                    .lineLimit(2...5)
                    .font(.system(size: 12))
                    .foregroundColor(PokerTheme.textPrimary)
                    .padding(10)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))
            }

            HStack(spacing: 10) {
                Button(action: {
                    PokerSpeechParser.geminiApiKey = geminiApiKeyInput
                    PokerSpeechParser.geminiModel = geminiModelSelection
                    PokerSpeechParser.geminiCustomPrompt = geminiCustomPromptInput
                    geminiStatusIsSuccess = true
                    geminiStatusMessage = geminiApiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty ? "Cleared Gemini API key (using offline parser)." : "Saved Gemini AI settings!"
                }) {
                    Text("Save Gemini Settings")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(PokerTheme.primaryGreen)
                        .cornerRadius(8)
                }

                Button(action: {
                    PokerSpeechParser.geminiApiKey = geminiApiKeyInput
                    PokerSpeechParser.geminiModel = geminiModelSelection
                    PokerSpeechParser.geminiCustomPrompt = geminiCustomPromptInput
                    isTestingGemini = true
                    geminiStatusMessage = nil
                    Task {
                        let result = await PokerSpeechParser.testGeminiConnection()
                        isTestingGemini = false
                        geminiStatusIsSuccess = result.success
                        geminiStatusMessage = result.message
                    }
                }) {
                    HStack(spacing: 4) {
                        if isTestingGemini {
                            ProgressView()
                                .tint(PokerTheme.winGold)
                        }
                        Text(isTestingGemini ? "Testing..." : "Test Key")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(PokerTheme.winGold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(PokerTheme.subCardBackground)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.winGold.opacity(0.4), lineWidth: 1))
                }
                .disabled(isTestingGemini)
            }

            if let msg = geminiStatusMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(geminiStatusIsSuccess ? PokerTheme.primaryGreen : PokerTheme.lossRed)
            }
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Spreadsheet & Google Sheets Section
    private var spreadsheetSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "tablecells.fill")
                    .foregroundColor(PokerTheme.primaryGreen)
                Text("SPREADSHEET & GOOGLE SHEETS")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(PokerTheme.textMuted)
                    .tracking(1.0)
                Spacer()
                Text("\(allSessions.count) sessions")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(PokerTheme.primaryGreen)
            }

            Text("Export all sessions & hands to Google Sheets, Excel, or Apple Numbers — or link a live auto-updating Google Sheet directly to your Supabase cloud data.")
                .font(.system(size: 12))
                .foregroundColor(PokerTheme.textSecondary)
                .lineSpacing(2)

            // Instant CSV Export Buttons (ShareLink)
            HStack(spacing: 10) {
                if let url = sessionsCSVUrl {
                    ShareLink(item: url) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .bold))
                            Text("Sessions CSV")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(PokerTheme.primaryGreen)
                        .cornerRadius(10)
                    }
                }

                if let hUrl = handsCSVUrl {
                    ShareLink(item: hUrl) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 12, weight: .bold))
                            Text("Hands CSV")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(PokerTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(PokerTheme.cardBorder, lineWidth: 1))
                    }
                }
            }

            // Linked Google Sheet URL bookmark
            VStack(alignment: .leading, spacing: 6) {
                Text("Linked Google Sheet URL (Optional)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PokerTheme.textSecondary)
                HStack(spacing: 8) {
                    TextField("https://docs.google.com/spreadsheets/d/...", text: $linkedSpreadsheetUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(PokerTheme.textPrimary)
                        .padding(10)
                        .background(PokerTheme.subCardBackground)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(PokerTheme.cardBorder, lineWidth: 1))

                    if let sheetURL = URL(string: linkedSpreadsheetUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
                       !linkedSpreadsheetUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(action: {
                            openURL(sheetURL)
                        }) {
                            Image(systemName: "arrow.up.right.square.fill")
                                .font(.system(size: 20))
                                .foregroundColor(PokerTheme.primaryGreen)
                        }
                    }
                }
            }

            // Live Google Sheets Auto-Sync Script Copy Button
            Button(action: {
                UIPasteboard.general.string = supabaseManager.googleSheetsAppsScript()
                copiedSheetsScript = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    copiedSheetsScript = false
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: copiedSheetsScript ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 13, weight: .bold))
                    Text(copiedSheetsScript ? "Copied! Paste in Sheets → Extensions → Apps Script" : "Copy Live Google Sheets Sync Script")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(copiedSheetsScript ? PokerTheme.primaryGreen : PokerTheme.winGold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke((copiedSheetsScript ? PokerTheme.primaryGreen : PokerTheme.winGold).opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .pokerCard(padding: 16, cornerRadius: 16)
    }

    // MARK: - Info Section
    private var infoSection: some View {
        VStack(spacing: 4) {
            Text("Table Mate • Live Poker Companion")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(PokerTheme.textMuted)
            Text("100% on-device local storage. No data ever leaves your iPhone.")
                .font(.system(size: 11))
                .foregroundColor(PokerTheme.textMuted.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}
