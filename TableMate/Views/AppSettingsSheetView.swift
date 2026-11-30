import SwiftUI
import SwiftData

public struct AppSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Session.createdAt, order: .reverse) private var allSessions: [Session]
    @ObservedObject private var supabaseManager = SupabaseSyncManager.shared

    @AppStorage("poker_hands_per_hour_default") private var handsPerHourDefault: Double = 30.0
    @AppStorage("app_theme") private var currentThemeRaw: String = AppTheme.pokerFelt.rawValue
    @AppStorage("default_checkin_interval") private var defaultCheckInInterval: Int = 20

    @State private var customHphText: String = ""
    @State private var selectedPreset: Double = 30.0
    @State private var supabaseUrlInput: String = ""
    @State private var supabaseAnonKeyInput: String = ""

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
                        // Section 1: Hands Per Hour
                        handsPerHourSection

                        // Section 2: Stealth Themes
                        themeSection

                        // Section 3: Check-in Cadence
                        checkInIntervalSection

                        // Section 4: Supabase Cloud Sync
                        supabaseSyncSection

                        // Section 5: Info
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

    // MARK: - Check-in Cadence Section
    private var checkInIntervalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DEFAULT CHECK-IN INTERVAL")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(PokerTheme.textMuted)
                .tracking(1.0)

            HStack(spacing: 8) {
                ForEach([15, 20, 30, 45, 60], id: \.self) { mins in
                    Button(action: {
                        defaultCheckInInterval = mins
                    }) {
                        Text("\(mins)m")
                            .font(.system(size: 13, weight: .bold))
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
                let f = DateFormatter()
                f.dateFormat = "h:mm a"
                Text("Last synced: \(f.string(from: last))")
                    .font(.system(size: 11))
                    .foregroundColor(PokerTheme.textMuted)
            }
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
