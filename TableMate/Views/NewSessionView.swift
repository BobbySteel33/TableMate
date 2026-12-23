import SwiftUI
import SwiftData
import UserNotifications

public struct NewSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    public var onSessionStarted: ((Session) -> Void)?

    @AppStorage("default_checkin_interval") private var defaultCheckInInterval: Int = 20

    @State private var venue: String = ""
    @State private var game: String = "$1/$2 NLH"
    @State private var buyInText: String = ""
    @State private var checkInIntervalMinutes: Int = 20
    @State private var plannedLengthHours: Int = 6

    @State private var showingPermissionDeniedAlert = false
    @State private var isScheduling = false

    private let venueQuickPicks = ["PBKC", "Seminole Hard Rock", "Isle Casino", "Bellagio", "Aria", "Horseshoe", "Commerce", "Home Game"]
    private let gameQuickPicks = ["$1/$2 NLH", "$1/$3 NLH", "$2/$5 NLH", "$5/$10 NLH", "$1/$2 PLO", "$2/$2 PLO"]
    private let buyInQuickPicks = [100, 200, 300, 400, 500, 1000]

    private var calculatedCheckInsCount: Int {
        guard checkInIntervalMinutes > 0 else { return 0 }
        return (plannedLengthHours * 60) / checkInIntervalMinutes
    }

    public init(onSessionStarted: ((Session) -> Void)? = nil) {
        self.onSessionStarted = onSessionStarted
        let savedDefault = UserDefaults.standard.object(forKey: "default_checkin_interval") as? Int ?? 20
        _checkInIntervalMinutes = State(initialValue: savedDefault)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PokerTheme.feltGradient
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        // Header
                        VStack(spacing: 6) {
                            HStack(spacing: 10) {
                                ChipIconView(size: 32, monogram: "TM")
                                Text("Table Mate")
                                    .font(.system(size: 28, weight: .bold, design: .serif))
                                    .foregroundColor(PokerTheme.textPrimary)
                            }
                            Text("Session Setup")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(PokerTheme.textSecondary)
                        }
                        .padding(.top, 16)

                        // Main Card with Form Fields
                        VStack(spacing: 0) {
                            // Venue Field
                            venueRow
                            Divider().background(PokerTheme.cardBorder)

                            // Game Field
                            gameRow
                            Divider().background(PokerTheme.cardBorder)

                            // Buy-in Field
                            buyInRow
                            Divider().background(PokerTheme.cardBorder)

                            // Check-in Interval Field
                            intervalRow
                            Divider().background(PokerTheme.cardBorder)

                            // Planned Length Field
                            lengthRow
                        }
                        .background(PokerTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(PokerTheme.cardBorder, lineWidth: 1)
                        )

                        // Info Box
                        infoBox

                        // Start Button
                        startButton
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 36)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(PokerTheme.textSecondary)
                }
            }
            .alert("Notification Permission Required", isPresented: $showingPermissionDeniedAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Table Mate sends check-in prompts while you play at the table without using battery-draining background timers. Please enable notifications in Settings to start your session.")
            }
        }
    }

    // MARK: - Rows

    private var venueRow: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 22))
                .foregroundColor(PokerTheme.primaryGreen)
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Casino / Venue")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)

                HStack {
                    TextField("Type casino name...", text: $venue)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                        .autocorrectionDisabled()

                    if !venue.isEmpty {
                        Button(action: { venue = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(PokerTheme.textMuted)
                        }
                    }
                }

                // Quick picks
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(venueQuickPicks, id: \.self) { v in
                            Button(v) {
                                venue = v
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(venue == v ? PokerTheme.primaryGreen.opacity(0.3) : PokerTheme.subCardBackground)
                            .foregroundColor(venue == v ? PokerTheme.primaryGreen : PokerTheme.textSecondary)
                            .cornerRadius(8)
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(16)
    }

    private var gameRow: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "suit.club.fill")
                .font(.system(size: 20))
                .foregroundColor(PokerTheme.primaryGreen)
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Game")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)

                HStack {
                    TextField("Game / stakes", text: $game)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)
                        .autocorrectionDisabled()

                    if !game.isEmpty {
                        Button(action: { game = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(PokerTheme.textMuted)
                        }
                    }
                }

                // Quick picks
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(gameQuickPicks, id: \.self) { g in
                            Button(g) {
                                game = g
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(game == g ? PokerTheme.primaryGreen.opacity(0.3) : PokerTheme.subCardBackground)
                            .foregroundColor(game == g ? PokerTheme.primaryGreen : PokerTheme.textSecondary)
                            .cornerRadius(8)
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(16)
    }

    private var buyInRow: some View {
        HStack(alignment: .top, spacing: 14) {
            ChipIconView(size: 22, monogram: "$")
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Buy-in Amount")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)

                HStack(spacing: 4) {
                    Text("$")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)
                    TextField("Type amount (e.g. 200, 500)", text: $buyInText)
                        .keyboardType(.numberPad)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(PokerTheme.textPrimary)

                    if !buyInText.isEmpty {
                        Button(action: { buyInText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(PokerTheme.textMuted)
                        }
                    }
                }

                // Quick picks
                HStack(spacing: 6) {
                    ForEach(buyInQuickPicks, id: \.self) { amt in
                        Button("$\(amt)") {
                            buyInText = "\(amt)"
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(buyInText == "\(amt)" ? PokerTheme.primaryGreen.opacity(0.3) : PokerTheme.subCardBackground)
                        .foregroundColor(buyInText == "\(amt)" ? PokerTheme.primaryGreen : PokerTheme.textSecondary)
                        .cornerRadius(8)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
    }

    private let intervalOptions: [(minutes: Int, label: String)] = [
        (0, "None (manual chat — no alerts)"),
        (10, "10 min (fast action)"),
        (15, "15 min"),
        (20, "20 min (default)"),
        (25, "25 min"),
        (30, "30 min"),
        (45, "45 min"),
        (60, "60 min (1 hour)")
    ]

    private var intervalRow: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: checkInIntervalMinutes == 0 ? "bell.slash" : "clock")
                .font(.system(size: 20))
                .foregroundColor(PokerTheme.primaryGreen)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text("Check-in interval")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)

                Text(checkInIntervalMinutes == 0 ? "None (Manual)" : "\(checkInIntervalMinutes) minutes")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
            }

            Spacer()

            Menu {
                ForEach(intervalOptions, id: \.minutes) { opt in
                    Button(action: {
                        checkInIntervalMinutes = opt.minutes
                    }) {
                        HStack {
                            Text(opt.label)
                            if checkInIntervalMinutes == opt.minutes {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(checkInIntervalMinutes == 0 ? "None" : "\(checkInIntervalMinutes) min")
                        .font(.system(size: 14, weight: .bold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(PokerTheme.primaryGreen)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(PokerTheme.subCardBackground)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(PokerTheme.cardBorder, lineWidth: 1)
                )
            }
        }
        .padding(16)
    }

    private var lengthRow: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "stopwatch")
                .font(.system(size: 20))
                .foregroundColor(PokerTheme.primaryGreen)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text("Planned length")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PokerTheme.textMuted)

                Text("\(plannedLengthHours) hours")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(PokerTheme.textPrimary)
            }

            Spacer()

            Picker("Planned Length", selection: $plannedLengthHours) {
                Text("3h").tag(3)
                Text("4h").tag(4)
                Text("5h").tag(5)
                Text("6h").tag(6)
                Text("8h").tag(8)
            }
            .pickerStyle(.menu)
            .tint(PokerTheme.primaryGreen)
        }
        .padding(16)
    }

    // MARK: - Info Box (Matching Mockup 1)
    private var infoBox: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: checkInIntervalMinutes == 0 ? "message.fill" : "info.circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(PokerTheme.primaryGreen)

            VStack(alignment: .leading, spacing: 3) {
                if checkInIntervalMinutes == 0 {
                    Text("Manual chat mode (No notifications)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)

                    Text("No timed check-in alerts will be sent — session chat stays open waiting for your hand inputs.")
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textSecondary)
                        .lineLimit(2)
                } else {
                    Text("\(calculatedCheckInsCount) check-ins will be scheduled")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(PokerTheme.primaryGreen)

                    Text("Check-ins will arrive every \(checkInIntervalMinutes) min during this live session • ~ every \(checkInIntervalMinutes) min")
                        .font(.system(size: 12))
                        .foregroundColor(PokerTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(PokerTheme.cardBackground.opacity(0.85))
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(PokerTheme.primaryGreen.opacity(0.4), lineWidth: 1)
        )
    }

    // MARK: - Start Button
    private var startButton: some View {
        Button(action: {
            Task {
                await startSession()
            }
        }) {
            HStack(spacing: 8) {
                if isScheduling {
                    ProgressView()
                        .tint(.black)
                } else {
                    Text("START SESSION")
                        .font(.system(size: 17, weight: .heavy))
                        .tracking(0.5)
                }
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(PokerTheme.primaryGreen)
            .cornerRadius(16)
            .shadow(color: PokerTheme.primaryGreen.opacity(0.35), radius: 10, x: 0, y: 4)
        }
        .disabled(isScheduling)
    }

    private func startSession() async {
        isScheduling = true
        defer { isScheduling = false }

        // Only require notification permission when timed check-ins are enabled
        if checkInIntervalMinutes > 0 {
            let granted = await NotificationManager.shared.requestAuthorization()
            guard granted else {
                showingPermissionDeniedAlert = true
                return
            }
        }

        let cleanedBuyIn = Double(buyInText.replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)) ?? 200.0
        let cleanedVenue = venue.trimmingCharacters(in: .whitespaces)
        let finalVenue = cleanedVenue.isEmpty ? "Casino" : cleanedVenue
        let cleanedGame = game.trimmingCharacters(in: .whitespaces)
        let finalGame = cleanedGame.isEmpty ? "$1/$2 NLH" : cleanedGame

        let newSession = Session(
            venue: finalVenue,
            game: finalGame,
            buyIn: cleanedBuyIn,
            cashOut: nil,
            plannedLengthMinutes: plannedLengthHours * 60,
            checkInIntervalMinutes: checkInIntervalMinutes,
            status: .active,
            createdAt: Date()
        )

        modelContext.insert(newSession)
        try? modelContext.save()

        // Schedule check-ins only if interval > 0 (otherwise clears any stale notifications)
        NotificationManager.shared.scheduleSessionCheckIns(session: newSession)

        dismiss()
        onSessionStarted?(newSession)
    }
}
