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
                        "hero_position": h.effectiveHeroPosition as Any,
                        "villain_position": h.villainPosition as Any,
                        "hero_cards": h.effectiveHeroCards as Any,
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
                        "vpip": h.effectiveVpip,
                        "pfr": h.effectivePfr,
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

    // MARK: - SPREADSHEET & GOOGLE SHEETS EXPORT

    private func csvEscape(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        if cleaned.contains(",") || cleaned.contains("\"") {
            return "\"\(cleaned.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return cleaned
    }

    public func generateSessionsCSV(sessions: [Session]) -> String {
        var lines: [String] = [
            "Date,Start Time,End Time,Duration (min),Duration,Venue,Game,Status,Buy-In,Cash-Out,Net Profit,Hourly Rate,Hands Logged,Est Hands Dealt,VPIP %,PFR %,Won,Lost,Whiffed,Won Preflop,Check-Ins,Mood Timeline"
        ]

        let sorted = sessions.sorted(by: { $0.createdAt > $1.createdAt })
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        for s in sorted {
            let dateStr = dateFormatter.string(from: s.date)
            let startStr = s.startTimeFormatted
            let endStr = s.endTimeFormatted ?? (s.status == .paused ? "Paused" : "Live")
            let durationMins = max(1, Int(round(s.elapsedSeconds / 60.0)))
            let hours = max(s.elapsedSeconds / 3600.0, 1.0 / 60.0)
            let cashOutVal = s.cashOut ?? s.buyIn
            let netVal = cashOutVal - s.buyIn
            let hourlyRate = netVal / hours
            let moods = s.checkIns
                .filter { $0.answeredAt != nil }
                .sorted(by: { ($0.answeredAt ?? $0.scheduledAt) < ($1.answeredAt ?? $1.scheduledAt) })
                .compactMap { $0.mentalState }
                .joined(separator: " -> ")

            let row: [String] = [
                csvEscape(dateStr),
                csvEscape(startStr),
                csvEscape(endStr),
                "\(durationMins)",
                csvEscape(s.elapsedFormatted),
                csvEscape(s.venue),
                csvEscape(s.game),
                csvEscape(s.statusRaw),
                String(format: "%.2f", s.buyIn),
                String(format: "%.2f", cashOutVal),
                String(format: "%.2f", netVal),
                String(format: "%.2f", hourlyRate),
                "\(s.handsCount)",
                "\(s.totalHandsDealt)",
                String(format: "%.1f", s.vpipPercentage),
                String(format: "%.1f", s.pfrPercentage),
                "\(s.wonCount)",
                "\(s.lostCount)",
                "\(s.whiffedCount)",
                "\(s.wonPreflopCount)",
                "\(s.completedCheckInsCount)",
                csvEscape(moods)
            ]
            lines.append(row.joined(separator: ","))
        }

        return lines.joined(separator: "\n")
    }

    public func generateHandsCSV(sessions: [Session]) -> String {
        var lines: [String] = [
            "Session Date,Venue,Game,Hand Time,Headline,Hero Position,Villain Position,Hero Cards,VPIP,PFR,Outcome,Pot Size,Profit/Loss,Effective Stacks,Preflop,Flop,Turn,River,Result,Notes"
        ]

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        for s in sessions.sorted(by: { $0.createdAt > $1.createdAt }) {
            let sDateStr = dateFormatter.string(from: s.date)
            for h in s.hands.sorted(by: { $0.createdAt > $1.createdAt }) {
                let row: [String] = [
                    csvEscape(sDateStr),
                    csvEscape(s.venue),
                    csvEscape(s.game),
                    csvEscape(h.createdAt.formatted(date: .omitted, time: .shortened)),
                    csvEscape(h.headline ?? h.tag),
                    csvEscape(h.effectiveHeroPosition ?? ""),
                    csvEscape(h.villainPosition ?? ""),
                    csvEscape(h.effectiveHeroCards ?? ""),
                    h.effectiveVpip ? "TRUE" : "FALSE",
                    h.effectivePfr ? "TRUE" : "FALSE",
                    csvEscape(h.outcome?.title ?? ""),
                    h.potSize != nil ? String(format: "%.2f", h.potSize!) : "",
                    h.profitLoss != nil ? String(format: "%.2f", h.profitLoss!) : "",
                    csvEscape(h.effectiveStacks ?? ""),
                    csvEscape(h.preflopAction ?? ""),
                    csvEscape(h.flopAction ?? ""),
                    csvEscape(h.turnAction ?? ""),
                    csvEscape(h.riverAction ?? ""),
                    csvEscape(h.handResult ?? ""),
                    csvEscape(h.handNotes ?? "")
                ]
                lines.append(row.joined(separator: ","))
            }
        }

        return lines.joined(separator: "\n")
    }

    public func exportSessionsCSVFile(sessions: [Session]) -> URL? {
        let csv = generateSessionsCSV(sessions: sessions)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TableMate_Sessions.csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    public func exportHandsCSVFile(sessions: [Session]) -> URL? {
        let csv = generateHandsCSV(sessions: sessions)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TableMate_Hands.csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Generates a ready-to-paste Google Apps Script that live-syncs Supabase sessions & hands into Google Sheets.
    public func googleSheetsAppsScript() -> String {
        let baseUrl = supabaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let key = supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        // Paste into Google Sheets: Extensions -> Apps Script -> Save -> Run syncTableMate()
        const SUPABASE_URL = "\(baseUrl)";
        const SUPABASE_KEY = "\(key)";

        function onOpen() {
          SpreadsheetApp.getUi()
            .createMenu("Table Mate")
            .addItem("Sync Sessions & Hands", "syncTableMate")
            .addToUi();
        }

        function resolveHandMeta(h) {
          const text = ((h.headline || "") + " " + (h.tag || "") + " " + (h.preflop_action || "")).trim();
          const lower = text.toLowerCase();
          const noVpip = /(did not vpip|didn't vpip|didnt vpip|no vpip|0 vpip|not vpip|no hands played|0 hands|folded all)/i.test(lower);
          if (noVpip) {
            return { vpip: false, pfr: false, pos: "", cards: "" };
          }
          const isPfr = !!h.pfr || /\\b(open|opens|opened|iso|isolated|raise|raises|raised|3-bet|3bet|3 bet|4-bet|4bet|squeeze|shove pre|jammed pre)\\b|3\\s*!|4\\s*!/i.test(lower);
          const isVpip = isPfr || !!h.vpip;

          let pos = h.hero_position || "";
          if (!pos) {
            const posChecks = [
              [/\\butg\\+1\\b/i, "UTG+1"], [/\\butg\\b|under the gun/i, "UTG"],
              [/\\bmp\\b/i, "MP"], [/\\blj\\b|lojack/i, "LJ"], [/\\bhj\\b|hijack/i, "HJ"],
              [/\\bco\\b|cutoff/i, "CO"], [/\\bbtn\\b|\\bbutton\\b/i, "BTN"],
              [/\\bsb\\b|small blind/i, "SB"], [/\\bbb\\b|big blind/i, "BB"]
            ];
            for (const [re, label] of posChecks) {
              if (re.test(text)) { pos = label; break; }
            }
          }

          let cards = h.hero_cards || "";
          if (!cards) {
            const re = /\\b([AKQJT2-9akqjt])([AKQJT2-9akqjt])([soSO]?)\\b/g;
            let m;
            while ((m = re.exec(text)) !== null) {
              if (m[0] === "at" || m[0] === "as" || m[0] === "to") continue;
              const r1 = m[1].toUpperCase(), r2 = m[2].toUpperCase(), s = (m[3] || "").toLowerCase();
              cards = (r1 === r2) ? (r1 + "♠ " + r2 + "♦") : (s === "s" ? (r1 + "♠ " + r2 + "♠") : (r1 + "♠ " + r2 + "♦"));
              break;
            }
          }
          return { vpip: isVpip, pfr: isPfr, pos, cards };
        }

        function syncTableMate() {
          const url = SUPABASE_URL + "/rest/v1/sessions?select=*,hands(*)&order=created_at.desc";
          const res = UrlFetchApp.fetch(url, {
            headers: { "apikey": SUPABASE_KEY, "Authorization": "Bearer " + SUPABASE_KEY }
          });
          const sessions = JSON.parse(res.getContentText());
          const ss = SpreadsheetApp.getActiveSpreadsheet();

          let sSheet = ss.getSheetByName("Sessions") || ss.insertSheet("Sessions");
          sSheet.clear();
          const sRows = [["Date","Start Time","End Time","Duration (min)","Venue","Game","Status","Buy-In","Cash-Out","Net Profit","Hourly Rate","Hands","VPIP %","PFR %"]];
          const hRows = [["Session Date","Venue","Game","Time","Headline","Position","Cards","VPIP","PFR","Outcome","Pot","Profit/Loss","Preflop","Flop","Turn","River","Notes"]];

          sessions.forEach(s => {
            const start = new Date(s.created_at);
            const end = s.ended_at ? new Date(s.ended_at) : null;
            const mins = (end && end > start) ? Math.max(1, Math.round((end - start) / 60000)) : (s.planned_length_minutes || 240);
            const bi = Number(s.buy_in || 0);
            const co = s.cash_out != null ? Number(s.cash_out) : bi;
            const net = co - bi;
            const hourly = net / Math.max(mins / 60, 0.25);
            const hands = s.hands || [];
            const resolved = hands.map(h => ({ h, meta: resolveHandMeta(h) }));
            const playedHands = resolved.filter(x => x.meta.vpip);
            const dealt = Math.max(playedHands.length, Math.round((mins / 60) * (s.hands_per_hour || 30)));
            const vpipCount = playedHands.length;
            const pfrCount = resolved.filter(x => x.meta.pfr).length;

            sRows.push([
              Utilities.formatDate(start, Session.getScriptTimeZone(), "yyyy-MM-dd"),
              Utilities.formatDate(start, Session.getScriptTimeZone(), "h:mm a"),
              end ? Utilities.formatDate(end, Session.getScriptTimeZone(), "h:mm a") : (s.status || "Live"),
              mins, s.venue || "", s.game || "", s.status || "",
              bi, co, net, Number(hourly.toFixed(2)), playedHands.length,
              dealt > 0 ? Number(((vpipCount / dealt) * 100).toFixed(1)) : 0,
              dealt > 0 ? Number(((pfrCount / dealt) * 100).toFixed(1)) : 0
            ]);

            resolved.forEach(({ h, meta }) => {
              const hDate = h.created_at ? new Date(h.created_at) : start;
              hRows.push([
                Utilities.formatDate(start, Session.getScriptTimeZone(), "yyyy-MM-dd"),
                s.venue || "", s.game || "",
                Utilities.formatDate(hDate, Session.getScriptTimeZone(), "h:mm a"),
                h.headline || h.tag || "", meta.pos, meta.cards,
                meta.vpip, meta.pfr, h.outcome || "", h.pot_size || "", h.profit_loss || "",
                h.preflop_action || "", h.flop_action || "", h.turn_action || "", h.river_action || "", h.hand_notes || ""
              ]);
            });
          });

          sSheet.getRange(1, 1, sRows.length, sRows[0].length).setValues(sRows);
          sSheet.getRange(1, 1, 1, sRows[0].length).setFontWeight("bold");

          let hSheet = ss.getSheetByName("Hands") || ss.insertSheet("Hands");
          hSheet.clear();
          hSheet.getRange(1, 1, hRows.length, hRows[0].length).setValues(hRows);
          hSheet.getRange(1, 1, 1, hRows[0].length).setFontWeight("bold");
        }
        """
    }
}
