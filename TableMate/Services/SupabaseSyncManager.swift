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

    private func formatCompactHandTag(heroCards: String?, fallbackText: String) -> String {
        let rankOrder = "AKQJT98765432"
        if let rawCards = heroCards?.trimmingCharacters(in: .whitespacesAndNewlines), !rawCards.isEmpty {
            let normalized = rawCards
                .replacingOccurrences(of: "♠️", with: "s")
                .replacingOccurrences(of: "♠", with: "s")
                .replacingOccurrences(of: "♥️", with: "h")
                .replacingOccurrences(of: "♥", with: "h")
                .replacingOccurrences(of: "♦️", with: "d")
                .replacingOccurrences(of: "♦", with: "d")
                .replacingOccurrences(of: "♣️", with: "c")
                .replacingOccurrences(of: "♣", with: "c")
                .replacingOccurrences(of: "10", with: "T")
            if let regex = try? NSRegularExpression(pattern: "(?i)([AKQJT2-9])([shdc])") {
                let ns = normalized as NSString
                let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
                if matches.count >= 2 {
                    let r1 = ns.substring(with: matches[0].range(at: 1)).uppercased()
                    let s1 = ns.substring(with: matches[0].range(at: 2)).lowercased()
                    let r2 = ns.substring(with: matches[1].range(at: 1)).uppercased()
                    let s2 = ns.substring(with: matches[1].range(at: 2)).lowercased()
                    if r1 == r2 { return "\(r1)\(r2)" }
                    let i1 = rankOrder.firstIndex(of: Character(r1)) ?? rankOrder.endIndex
                    let i2 = rankOrder.firstIndex(of: Character(r2)) ?? rankOrder.endIndex
                    let (hi, lo) = i1 <= i2 ? (r1, r2) : (r2, r1)
                    return "\(hi)\(lo)\(s1 == s2 ? "s" : "o")"
                }
            }
        }
        let cleaned = fallbackText.replacingOccurrences(of: "10", with: "T")
        if let regex = try? NSRegularExpression(pattern: "\\b([AKQJT2-9])([AKQJT2-9])([so])?\\b", options: [.caseInsensitive]) {
            let ns = cleaned as NSString
            let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
            let skip: Set<String> = ["at", "as", "to", "so", "co", "bb", "sb", "ep", "mp", "lj", "hj", "in", "on", "no", "or", "is", "it", "up"]
            for m in matches {
                let tok = ns.substring(with: m.range)
                if skip.contains(tok.lowercased()) { continue }
                let r1 = ns.substring(with: m.range(at: 1)).uppercased()
                let r2 = ns.substring(with: m.range(at: 2)).uppercased()
                let s = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)).lowercased() : ""
                return r1 == r2 ? "\(r1)\(r2)" : "\(r1)\(r2)\(s)"
            }
        }
        return ""
    }

    private func inferPreflopActionLabel(text: String, isPfr: Bool, position: String) -> String {
        let lower = text.lowercased()
        if lower.range(of: "\\b4[\\s-]?bet\\b|4\\s*!", options: .regularExpression) != nil { return "4-bet" }
        if lower.range(of: "\\b3[\\s-]?bet\\b|3\\s*!|\\bsqueeze\\b", options: .regularExpression) != nil { return "3-bet" }
        if lower.range(of: "\\biso\\b|\\bisolat", options: .regularExpression) != nil { return "Iso" }
        if lower.range(of: "\\b(open|opens|opened|raise|raises|raised|rfi|shove pre|jammed pre)\\b", options: .regularExpression) != nil { return "Open" }
        if lower.range(of: "\\bcomplete", options: .regularExpression) != nil { return "Complete" }
        if lower.range(of: "\\bover[\\s-]?limp|\\blimp[\\s-]?behind", options: .regularExpression) != nil { return "Overlimp" }
        if lower.range(of: "\\blimp", options: .regularExpression) != nil { return "Limp" }
        if lower.range(of: "\\bflat", options: .regularExpression) != nil { return "Flat" }
        if lower.range(of: "\\b(call|defend)", options: .regularExpression) != nil { return "Call" }
        if isPfr { return "Open" }
        if position.uppercased() == "SB" { return "Complete" }
        return "Call"
    }

    public func generateHandsCSV(sessions: [Session]) -> String {
        var lines: [String] = [
            "Hand ID,Check-in ID,Session ID,Date,Venue,Hand tag,Action,Position,Outcome,Notes"
        ]

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        // Chronological order so S001, C001, H001 IDs stay stable
        let chronoSessions = sessions.sorted(by: { $0.createdAt < $1.createdAt })
        var checkInNumbering: [UUID: String] = [:]
        var checkInCounter = 0
        var handCounter = 0

        for (sIdx, s) in chronoSessions.enumerated() {
            let sCode = String(format: "S%03d", sIdx + 1)
            let sDateStr = dateFormatter.string(from: s.date)

            for ci in s.checkIns.sorted(by: { $0.scheduledAt < $1.scheduledAt }) {
                checkInCounter += 1
                checkInNumbering[ci.id] = String(format: "C%03d", checkInCounter)
            }

            for h in s.hands.sorted(by: { $0.createdAt < $1.createdAt }) {
                guard h.effectiveVpip else { continue }
                handCounter += 1
                let hCode = String(format: "H%03d", handCounter)
                let cCode = h.checkInId.flatMap { checkInNumbering[$0] } ?? "—"
                let combinedText = [h.headline, h.tag, h.preflopAction].compactMap { $0 }.joined(separator: " ")
                let pos = h.effectiveHeroPosition ?? ""
                let handTag = formatCompactHandTag(heroCards: h.effectiveHeroCards, fallbackText: combinedText)
                let actionLabel = inferPreflopActionLabel(text: combinedText, isPfr: h.effectivePfr, position: pos)
                let outcomeLabel: String = {
                    switch h.outcome {
                    case .won: return "Won"
                    case .wonPreflop: return "Won preflop"
                    case .lost: return "Lost"
                    case .whiffed: return "Whiffed"
                    case .none: return ""
                    }
                }()
                let notesParts = [h.handNotes, h.handResult].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let notesText = notesParts.isEmpty ? "" : notesParts.joined(separator: " | ")

                let row: [String] = [
                    csvEscape(hCode),
                    csvEscape(cCode),
                    csvEscape(sCode),
                    csvEscape(sDateStr),
                    csvEscape(s.venue),
                    csvEscape(handTag),
                    csvEscape(actionLabel),
                    csvEscape(pos),
                    csvEscape(outcomeLabel),
                    csvEscape(notesText)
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

    /// Generates a ready-to-paste Google Apps Script that live-syncs Supabase sessions, check-ins, & hands
    /// into a cleanly formatted Google Sheet (forest-green headers, S001/C001/H001 IDs, blue session dividers,
    /// and Date + Venue preserved in the Hands tab).
    public func googleSheetsAppsScript() -> String {
        let baseUrl = supabaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let key = supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        // Paste into Google Sheets: Extensions -> Apps Script -> Save -> Run syncTableMate()
        const SUPABASE_URL = "\(baseUrl)";
        const SUPABASE_KEY = "\(key)";

        const THEME = {
          headerBg: "#1B4332",     // Deep forest green header
          headerFg: "#FFFFFF",
          dividerBg: "#3B82F6",    // Blue separator bar between sessions
          rowBg: "#FEFCE8",        // Soft warm cream input cells
          rowAltBg: "#FFFFFF",
          borderColor: "#E5E7EB",
          blueText: "#1D4ED8",
          greenText: "#15803D",
          redText: "#DC2626",
          darkText: "#111827",
          mutedText: "#4B5563"
        };

        function onOpen() {
          SpreadsheetApp.getUi()
            .createMenu("Table Mate")
            .addItem("Sync Sessions, Check-ins & Hands", "syncTableMate")
            .addToUi();
        }

        function padId(prefix, num) {
          return prefix + String(num).padStart(3, "0");
        }

        function extractCompactHandTag(heroCards, fallbackText) {
          const rankOrder = "AKQJT98765432";
          const rawCards = (heroCards || "").trim();
          if (rawCards) {
            const norm = rawCards
              .replace(/♠️?/g, "s").replace(/♥️?/g, "h")
              .replace(/♦️?/g, "d").replace(/♣️?/g, "c")
              .replace(/10/g, "T");
            const matches = [];
            const re = /([AKQJT2-9])([shdc])/gi;
            let m;
            while ((m = re.exec(norm)) !== null) {
              matches.push({ r: m[1].toUpperCase(), s: m[2].toLowerCase() });
            }
            if (matches.length >= 2) {
              const r1 = matches[0].r, s1 = matches[0].s;
              const r2 = matches[1].r, s2 = matches[1].s;
              if (r1 === r2) return r1 + r2;
              const hiFirst = rankOrder.indexOf(r1) <= rankOrder.indexOf(r2);
              const hi = hiFirst ? r1 : r2;
              const lo = hiFirst ? r2 : r1;
              return hi + lo + (s1 === s2 ? "s" : "o");
            }
          }

          const clean = (fallbackText || "")
            .replace(/\\$\\s*\\d+(?:\\.\\d+)?/g, " ")
            .replace(/10/g, "T");
          const skip = { at:1, as:1, to:1, so:1, co:1, bb:1, sb:1, ep:1, mp:1, lj:1, hj:1, in:1, on:1, no:1, or:1, is:1, it:1, up:1 };
          const reShort = /\\b([AKQJT2-9])([AKQJT2-9])([so])?\\b/gi;
          let ms;
          while ((ms = reShort.exec(clean)) !== null) {
            const tok = ms[0];
            if (skip[tok.toLowerCase()]) continue;
            if (/^[a-z]{2}$/.test(tok)) continue; // skip lowercase English words
            const r1 = ms[1].toUpperCase();
            const r2 = ms[2].toUpperCase();
            const s = (ms[3] || "").toLowerCase();
            if (r1 === r2) return r1 + r2;
            return r1 + r2 + s;
          }
          return "";
        }

        function inferPreflopAction(text, isPfr, pos) {
          const lower = (text || "").toLowerCase();
          if (/\\b4[\\s-]?bet\\b|4\\s*!/i.test(lower)) return "4-bet";
          if (/\\b3[\\s-]?bet\\b|3\\s*!|\\bsqueeze\\b/i.test(lower)) return "3-bet";
          if (/\\biso\\b|\\bisolat/i.test(lower)) return "Iso";
          if (/\\b(open|opens|opened|raise|raises|raised|rfi|shove pre|jammed pre)\\b/i.test(lower)) return "Open";
          if (/\\bcomplete/i.test(lower)) return "Complete";
          if (/\\bover[\\s-]?limp|\\blimp[\\s-]?behind/i.test(lower)) return "Overlimp";
          if (/\\blimp/i.test(lower)) return "Limp";
          if (/\\bflat/i.test(lower)) return "Flat";
          if (/\\b(call|defend)/i.test(lower)) return "Call";
          if (isPfr) return "Open";
          if ((pos || "").toUpperCase() === "SB") return "Complete";
          return "Call";
        }

        function formatOutcomeLabel(raw) {
          const low = (raw || "").trim().toLowerCase();
          if (low === "won") return "Won";
          if (low === "wonpreflop" || low === "won_preflop" || low === "won preflop") return "Won preflop";
          if (low === "lost") return "Lost";
          if (low === "whiffed") return "Whiffed";
          return raw || "";
        }

        function resolveHandMeta(h) {
          const text = ((h.headline || "") + " " + (h.tag || "") + " " + (h.preflop_action || "")).trim();
          const lower = text.toLowerCase();
          const noVpip = /(did not vpip|didn't vpip|didnt vpip|no vpip|0 vpip|not vpip|no hands played|0 hands|folded all|^\\s*(0|none|nothing|nada)\\s*$)/i.test(lower);
          if (noVpip || h.vpip === false) {
            return { vpip: false, pfr: false, pos: "", handTag: "", action: "", outcome: "", notes: "" };
          }

          const isPfr = !!h.pfr || /\\b(open|opens|opened|iso|isolated|raise|raises|raised|3-bet|3bet|3 bet|4-bet|4bet|squeeze|shove pre|jammed pre)\\b|3\\s*!|4\\s*!/i.test(lower);
          const isVpip = isPfr || !!h.vpip;

          let pos = (h.hero_position || "").trim().toUpperCase();
          if (!pos) {
            const posChecks = [
              [/\\butg\\+2\\b/i, "UTG+2"], [/\\butg\\+1\\b/i, "UTG+1"], [/\\butg\\b|under the gun/i, "UTG"],
              [/\\bep\\b/i, "EP"], [/\\bmp\\b/i, "MP"], [/\\blj\\b|lojack/i, "LJ"], [/\\bhj\\b|hijack/i, "HJ"],
              [/\\bco\\b|cutoff/i, "CO"], [/\\bbtn\\b|\\bbutton\\b/i, "BTN"],
              [/\\bsb\\b|small blind/i, "SB"], [/\\bbb\\b|big blind/i, "BB"]
            ];
            for (const [re, label] of posChecks) {
              if (re.test(text)) { pos = label; break; }
            }
          }

          const handTag = extractCompactHandTag(h.hero_cards, text);
          const action = inferPreflopAction(text, isPfr, pos);
          const outcome = formatOutcomeLabel(h.outcome);

          const noteBits = [];
          const cleanNote = (h.hand_notes || "").trim();
          const cleanRes = (h.hand_result || "").trim();
          if (cleanNote) noteBits.push(cleanNote);
          if (cleanRes && cleanRes !== cleanNote) noteBits.push(cleanRes);
          if (noteBits.length === 0 && h.tag && h.tag.trim().length > 22) {
            noteBits.push(h.tag.trim());
          }
          const notes = noteBits.join(" | ");

          return { vpip: isVpip, pfr: isPfr, pos, handTag, action, outcome, notes };
        }

        function setupBannerAndHeader(sheet, title, subtitle, headers, colWidths) {
          sheet.clear();
          sheet.clearFormats();
          const numCols = headers.length;

          sheet.getRange(1, 1).setValue(title).setFontWeight("bold").setFontSize(11).setFontColor(THEME.darkText);
          sheet.getRange(2, 1).setValue(subtitle).setFontSize(9).setFontColor(THEME.mutedText);
          sheet.getRange(1, 1, 1, numCols).merge();
          sheet.getRange(2, 1, 1, numCols).merge().setWrap(true);

          const headerRange = sheet.getRange(3, 1, 1, numCols);
          headerRange.setValues([headers])
            .setBackground(THEME.headerBg)
            .setFontColor(THEME.headerFg)
            .setFontWeight("bold")
            .setFontSize(10)
            .setVerticalAlignment("middle");

          sheet.setRowHeight(1, 24);
          sheet.setRowHeight(2, 30);
          sheet.setRowHeight(3, 28);
          sheet.setFrozenRows(3);

          colWidths.forEach((w, idx) => sheet.setColumnWidth(idx + 1, w));
        }

        function syncTableMate() {
          const tz = Session.getScriptTimeZone();
          const url = SUPABASE_URL + "/rest/v1/sessions?select=*,hands(*),check_ins(*)&order=created_at.asc";
          const res = UrlFetchApp.fetch(url, {
            headers: { "apikey": SUPABASE_KEY, "Authorization": "Bearer " + SUPABASE_KEY }
          });
          const sessions = JSON.parse(res.getContentText());
          const ss = SpreadsheetApp.getActiveSpreadsheet();

          // Ensure sheets exist in clean tab order: Dashboard, Sessions, Check-ins, Hands
          const dashSheet = ss.getSheetByName("Dashboard") || ss.insertSheet("Dashboard");
          const sSheet = ss.getSheetByName("Sessions") || ss.insertSheet("Sessions");
          const ciSheet = ss.getSheetByName("Check-ins") || ss.insertSheet("Check-ins");
          const hSheet = ss.getSheetByName("Hands") || ss.insertSheet("Hands");

          // --- 1. PREPARE DATA IN CHRONOLOGICAL ORDER (S001, C001, H001) ---
          const sData = [];
          const ciRows = [];
          const ciDividerIndices = [];
          const hRows = [];
          const hDividerIndices = [];

          let ciCounter = 0;
          let handCounter = 0;

          sessions.forEach((s, sIdx) => {
            const sCode = padId("S", sIdx + 1);
            const start = new Date(s.created_at);
            const end = s.ended_at ? new Date(s.ended_at) : null;
            const dateStr = Utilities.formatDate(start, tz, "yyyy-MM-dd");
            const startStr = Utilities.formatDate(start, tz, "h:mm a");
            const endStr = end ? Utilities.formatDate(end, tz, "h:mm a") : (s.status || "Live");
            const rawMins = (end && end > start) ? Math.round((end - start) / 60000) : (s.planned_length_minutes || 240);
            const mins = Math.max(1, Math.min(rawMins, 1440));
            const bi = Number(s.buy_in || 0);
            const co = s.cash_out != null ? Number(s.cash_out) : bi;
            const net = co - bi;
            const hourly = net / Math.max(mins / 60, 0.25);

            // Check-ins for this session
            const checkIns = (s.check_ins || []).slice().sort((a, b) => new Date(a.scheduled_at) - new Date(b.scheduled_at));
            const ciCodeByUuid = {};
            const handsByCheckIn = {};

            const rawHands = (s.hands || []).slice().sort((a, b) => new Date(a.created_at) - new Date(b.created_at));
            const resolvedHands = rawHands.map(h => ({ h, meta: resolveHandMeta(h) })).filter(x => x.meta.vpip);

            resolvedHands.forEach(({ h }) => {
              if (h.check_in_id) {
                handsByCheckIn[h.check_in_id] = (handsByCheckIn[h.check_in_id] || 0) + 1;
              }
            });

            if (checkIns.length > 0 && ciRows.length > 0) {
              ciDividerIndices.push(ciRows.length);
              ciRows.push(["", "", "", "", "", "", "", ""]);
            }
            checkIns.forEach(ci => {
              ciCounter += 1;
              const cCode = padId("C", ciCounter);
              ciCodeByUuid[ci.id] = cCode;
              const ciDate = new Date(ci.answered_at || ci.scheduled_at || s.created_at);
              ciRows.push([
                cCode,
                sCode,
                dateStr,
                s.venue || "",
                ci.number || "",
                Utilities.formatDate(ciDate, tz, "h:mm a"),
                ci.mental_state || "",
                handsByCheckIn[ci.id] || 0
              ]);
            });

            // Hands for this session
            if (resolvedHands.length > 0 && hRows.length > 0) {
              hDividerIndices.push(hRows.length);
              hRows.push(["", "", "", "", "", "", "", "", "", ""]);
            }
            resolvedHands.forEach(({ h, meta }) => {
              handCounter += 1;
              const hCode = padId("H", handCounter);
              const cCode = h.check_in_id && ciCodeByUuid[h.check_in_id] ? ciCodeByUuid[h.check_in_id] : "—";
              hRows.push([
                hCode,
                cCode,
                sCode,
                dateStr,
                s.venue || "",
                meta.handTag,
                meta.action,
                meta.pos,
                meta.outcome,
                meta.notes
              ]);
            });

            const dealt = s.manual_hands_dealt && s.manual_hands_dealt > 0
              ? Number(s.manual_hands_dealt)
              : Math.max(resolvedHands.length, Math.round((mins / 60) * (s.hands_per_hour || 30)));
            const vpipCount = resolvedHands.length;
            const pfrCount = resolvedHands.filter(x => x.meta.pfr).length;
            const wonCount = resolvedHands.filter(x => x.meta.outcome === "Won").length;
            const wonPreCount = resolvedHands.filter(x => x.meta.outcome === "Won preflop").length;
            const lostCount = resolvedHands.filter(x => x.meta.outcome === "Lost").length;
            const whiffCount = resolvedHands.filter(x => x.meta.outcome === "Whiffed").length;

            sData.push([
              sCode, dateStr, startStr, endStr, mins, s.venue || "", s.game || "", s.status || "",
              bi, co, net, Number(hourly.toFixed(2)), vpipCount, dealt,
              dealt > 0 ? Number((vpipCount / dealt).toFixed(3)) : 0,
              dealt > 0 ? Number((pfrCount / dealt).toFixed(3)) : 0,
              wonCount, wonPreCount, lostCount, whiffCount, checkIns.length
            ]);
          });

          // --- 2. RENDER SESSIONS TAB ---
          const sHeaders = [
            "Session ID", "Date", "Start", "End", "Mins", "Venue", "Game", "Status",
            "Buy-In", "Cash-Out", "Net Profit", "Hourly", "VPIP Hands", "Est Dealt",
            "VPIP %", "PFR %", "Won", "Won Preflop", "Lost", "Whiffed", "Check-ins"
          ];
          const sWidths = [80, 95, 78, 78, 55, 130, 95, 68, 75, 80, 85, 80, 80, 75, 68, 68, 55, 85, 55, 68, 75];
          setupBannerAndHeader(
            sSheet,
            "Sessions — live bankroll & volume tracker",
            "Auto-synced from Table Mate iPhone (Supabase). Whiffed counts as a loss in overall win rate.",
            sHeaders,
            sWidths
          );
          if (sData.length > 0) {
            const rng = sSheet.getRange(4, 1, sData.length, sHeaders.length);
            rng.setValues(sData)
              .setFontSize(10)
              .setBackground(THEME.rowBg)
              .setBorder(true, true, true, true, true, true, THEME.borderColor, SpreadsheetApp.BorderStyle.SOLID);
            sSheet.getRange(4, 1, sData.length, 1).setFontColor(THEME.greenText).setFontWeight("bold");
            sSheet.getRange(4, 9, sData.length, 4).setNumberFormat("$#,##0");
            sSheet.getRange(4, 15, sData.length, 2).setNumberFormat("0.0%");
            for (let i = 0; i < sData.length; i++) {
              const netVal = sData[i][10];
              const color = netVal >= 0 ? THEME.greenText : THEME.redText;
              sSheet.getRange(4 + i, 11, 1, 2).setFontColor(color).setFontWeight("bold");
            }
          }

          // --- 3. RENDER CHECK-INS TAB ---
          const ciHeaders = ["Check-in ID", "Session ID", "Date", "Venue", "Check-in #", "Time", "Mental State", "Hands Logged"];
          const ciWidths = [85, 80, 95, 135, 80, 80, 140, 95];
          setupBannerAndHeader(
            ciSheet,
            "Check-ins — interval mood & volume log",
            "Each Check-in ID (C001, C002, ...) links directly to the Hands tab. Blue bars separate sessions.",
            ciHeaders,
            ciWidths
          );
          if (ciRows.length > 0) {
            const rng = ciSheet.getRange(4, 1, ciRows.length, ciHeaders.length);
            rng.setValues(ciRows)
              .setFontSize(10)
              .setBackground(THEME.rowBg)
              .setBorder(true, true, true, true, true, true, THEME.borderColor, SpreadsheetApp.BorderStyle.SOLID);
            ciSheet.getRange(4, 1, ciRows.length, 1).setFontColor(THEME.blueText);
            ciSheet.getRange(4, 2, ciRows.length, 1).setFontColor(THEME.greenText);
            ciDividerIndices.forEach(idx => {
              const r = 4 + idx;
              ciSheet.getRange(r, 1, 1, ciHeaders.length).setBackground(THEME.dividerBg).setBorder(false, false, false, false, false, false);
              ciSheet.setRowHeight(r, 12);
            });
          }

          // --- 4. RENDER HANDS TAB (Matching screenshot style + Date & Venue) ---
          const hHeaders = ["Hand ID", "Check-in ID", "Session ID", "Date", "Venue", "Hand tag", "Action", "Position", "Outcome", "Notes"];
          const hWidths = [75, 85, 80, 95, 130, 80, 85, 75, 95, 360];
          setupBannerAndHeader(
            hSheet,
            "Hands — one row per hand, linked by Session & Check-in ID",
            "Action: Open / Iso / 3-bet / 4-bet count as PFR (raised preflop); Call / Flat / Complete are calls; Limp / Overlimp are limps. Outcome: Won / Won preflop / Lost / Whiffed.",
            hHeaders,
            hWidths
          );
          if (hRows.length > 0) {
            const rng = hSheet.getRange(4, 1, hRows.length, hHeaders.length);
            rng.setValues(hRows)
              .setFontSize(10)
              .setBackground(THEME.rowBg)
              .setBorder(true, true, true, true, true, true, THEME.borderColor, SpreadsheetApp.BorderStyle.SOLID);

            // Styling matching reference sheet: blue IDs/tags/actions/pos/outcome, green Session ID, dark Date/Venue/Notes
            hSheet.getRange(4, 1, hRows.length, 2).setFontColor(THEME.blueText);
            hSheet.getRange(4, 3, hRows.length, 1).setFontColor(THEME.greenText);
            hSheet.getRange(4, 4, hRows.length, 2).setFontColor(THEME.darkText);
            hSheet.getRange(4, 6, hRows.length, 4).setFontColor(THEME.blueText);
            hSheet.getRange(4, 10, hRows.length, 1).setFontColor(THEME.darkText);

            // Blue session separator bars
            hDividerIndices.forEach(idx => {
              const r = 4 + idx;
              hSheet.getRange(r, 1, 1, hHeaders.length).setBackground(THEME.dividerBg).setBorder(false, false, false, false, false, false);
              hSheet.setRowHeight(r, 12);
            });
          }

          // --- 5. RENDER DASHBOARD SUMMARY TAB ---
          const dHeaders = ["Metric", "Value", "Notes"];
          setupBannerAndHeader(
            dashSheet,
            "Table Mate — Live Poker Dashboard",
            "Auto-updated on " + Utilities.formatDate(new Date(), tz, "yyyy-MM-dd h:mm a") + ". Run Table Mate -> Sync Sessions, Check-ins & Hands anytime.",
            dHeaders,
            [200, 140, 320]
          );
          const lastS = Math.max(4, 3 + sData.length);
          const lastH = Math.max(4, 3 + hRows.length);
          const dashRows = [
            ["Total Sessions", "=COUNTA(Sessions!A4:A" + lastS + ")", "Logged in Table Mate"],
            ["Total Hours", "=ROUND(SUM(Sessions!E4:E" + lastS + ")/60, 1)", "Live table time"],
            ["Total Net Profit", "=SUM(Sessions!K4:K" + lastS + ")", "Cash-Out minus Buy-In"],
            ["Hourly Rate", "=IF(B5>0, B6/B5, 0)", "Net Profit / Total Hours"],
            ["VPIP Hands Logged", "=COUNTA(Hands!A4:A" + lastH + ")", "Played hands in Hands tab"],
            ["Overall VPIP %", "=IF(SUM(Sessions!N4:N" + lastS + ")>0, SUM(Sessions!M4:M" + lastS + ")/SUM(Sessions!N4:N" + lastS + "), 0)", "VPIP Hands / Est Hands Dealt"],
            ["Overall PFR %", '=IF(SUM(Sessions!N4:N' + lastS + ')>0, (COUNTIF(Hands!G4:G' + lastH + ',"Open")+COUNTIF(Hands!G4:G' + lastH + ',"Iso")+COUNTIF(Hands!G4:G' + lastH + ',"3-bet")+COUNTIF(Hands!G4:G' + lastH + ',"4-bet"))/SUM(Sessions!N4:N' + lastS + '), 0)', "Open / Iso / 3-bet / 4-bet"],
            ["Won (Postflop)", '=COUNTIF(Hands!I4:I' + lastH + ',"Won")', "Postflop wins"],
            ["Won Preflop", '=COUNTIF(Hands!I4:I' + lastH + ',"Won preflop")', "Took it down preflop"],
            ["Lost", '=COUNTIF(Hands!I4:I' + lastH + ',"Lost")', "Lost at showdown / postflop"],
            ["Whiffed (Counts as Loss)", '=COUNTIF(Hands!I4:I' + lastH + ',"Whiffed")', "Gave up postflop"]
          ];
          const dRng = dashSheet.getRange(4, 1, dashRows.length, 3);
          dRng.setValues(dashRows)
            .setFontSize(10)
            .setBackground(THEME.rowBg)
            .setBorder(true, true, true, true, true, true, THEME.borderColor, SpreadsheetApp.BorderStyle.SOLID);
          dashSheet.getRange(4, 1, dashRows.length, 1).setFontWeight("bold").setFontColor(THEME.darkText);
          dashSheet.getRange(4, 2, dashRows.length, 1).setFontWeight("bold").setFontColor(THEME.blueText);
          dashSheet.getRange("B6:B7").setNumberFormat("$#,##0");
          dashSheet.getRange("B9:B10").setNumberFormat("0.0%");
        }
        """
    }
}
