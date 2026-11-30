import Foundation
import SwiftData
import Combine

@MainActor
public final class SupabaseSyncManager: ObservableObject {
    public static let shared = SupabaseSyncManager()

    @Published public var isSyncing: Bool = false
    @Published public var lastSyncDate: Date? = nil
    @Published public var syncError: String? = nil
    @Published public var isConfigured: Bool = false

    private let defaults = UserDefaults.standard
    public static let supabaseUrlKey = "tablemate_supabase_url"
    public static let supabaseAnonKeyKey = "tablemate_supabase_anon_key"
    public static let defaultUrl = "https://uhoadimuercsktbblvxe.supabase.co"
    public static let defaultAnonKey = "sb_publishable_2ZE3rb5jXLMjE-XSh9Uu8g_ys6fMvX1"

    public var supabaseUrl: String {
        get { defaults.string(forKey: Self.supabaseUrlKey) ?? Self.defaultUrl }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.supabaseUrlKey)
            updateConfiguredStatus()
        }
    }

    public var supabaseAnonKey: String {
        get { defaults.string(forKey: Self.supabaseAnonKeyKey) ?? Self.defaultAnonKey }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.supabaseAnonKeyKey)
            updateConfiguredStatus()
        }
    }

    public init() {
        updateConfiguredStatus()
    }

    private func updateConfiguredStatus() {
        isConfigured = !supabaseUrl.isEmpty && !supabaseAnonKey.isEmpty && supabaseUrl.hasPrefix("https://")
    }

    // MARK: - PostgREST API Sync Implementation (Zero external dependencies)

    /// Upsert a single session and its hands & check-ins to Supabase
    public func syncSession(_ session: Session) async {
        guard isConfigured else { return }

        isSyncing = true
        syncError = nil

        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        // 1. Session payload
        let sessionPayload: [String: Any] = [
            "id": session.id.uuidString,
            "venue": session.venue,
            "game": session.game,
            "buy_in": session.buyIn,
            "cash_out": session.cashOut as Any,
            "planned_length_minutes": session.plannedLengthMinutes,
            "check_in_interval_minutes": session.checkInIntervalMinutes,
            "status": session.statusRaw,
            "created_at": dateFormatter.string(from: session.createdAt),
            "ended_at": session.endedAt.flatMap { dateFormatter.string(from: $0) } as Any,
            "hands_per_hour": session.effectiveHandsPerHour,
            "manual_hands_dealt": session.manualHandsDealt as Any
        ]

        do {
            try await postgrestUpsert(endpoint: "sessions", payload: [sessionPayload])

            // 2. Check-ins payload
            if !session.checkIns.isEmpty {
                let checkInPayloads: [[String: Any]] = session.checkIns.map { ci in
                    [
                        "id": ci.id.uuidString,
                        "session_id": session.id.uuidString,
                        "number": ci.number,
                        "scheduled_at": dateFormatter.string(from: ci.scheduledAt),
                        "answered_at": ci.answeredAt.flatMap { dateFormatter.string(from: $0) } as Any,
                        "mental_state": ci.mentalState as Any
                    ]
                }
                try await postgrestUpsert(endpoint: "check_ins", payload: checkInPayloads)
            }

            // 3. Hands payload
            if !session.hands.isEmpty {
                let handPayloads: [[String: Any]] = session.hands.map { h in
                    [
                        "id": h.id.uuidString,
                        "session_id": session.id.uuidString,
                        "check_in_id": h.checkInId?.uuidString as Any,
                        "tag": h.tag,
                        "hero_position": h.heroPosition as Any,
                        "villain_position": h.villainPosition as Any,
                        "hero_cards": h.heroCards as Any,
                        "headline": h.headline as Any,
                        "pot_size": h.potSize as Any,
                        "profit_loss": h.profitLoss as Any,
                        "effective_stacks": h.effectiveStacks as Any,
                        "villains_detail": h.villainsDetail as Any,
                        "preflop_action": h.preflopAction as Any,
                        "flop_action": h.flopAction as Any,
                        "turn_action": h.turnAction as Any,
                        "river_action": h.riverAction as Any,
                        "hand_result": h.handResult as Any,
                        "hand_notes": h.handNotes as Any,
                        "outcome": h.outcomeRaw as Any,
                        "vpip": h.vpip,
                        "pfr": h.pfr,
                        "created_at": dateFormatter.string(from: h.createdAt)
                    ]
                }
                try await postgrestUpsert(endpoint: "hands", payload: handPayloads)
            }

            lastSyncDate = Date()
            isSyncing = false
        } catch {
            print("Supabase sync error: \(error)")
            syncError = error.localizedDescription
            isSyncing = false
        }
    }

    /// Sync all sessions in the local database to cloud
    public func syncAll(sessions: [Session]) async {
        guard isConfigured else { return }
        for s in sessions {
            await syncSession(s)
        }
    }

    // Generic PostgREST upsert helper
    private func postgrestUpsert(endpoint: String, payload: [[String: Any]]) async throws {
        guard let baseUrl = URL(string: supabaseUrl) else {
            throw NSError(domain: "TableMate", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid Supabase URL"])
        }

        let url = baseUrl.appendingPathComponent("rest/v1/\(endpoint)")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Prefer resolution=merge-duplicates makes POST perform an UPSERT (insert or update on ID match)
        request.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer")

        let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [])
        request.httpBody = jsonData

        let (_, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            throw NSError(domain: "TableMate", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Supabase returned HTTP \(httpResponse.statusCode)"])
        }
    }
}
