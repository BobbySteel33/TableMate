import Foundation
import Speech
import AVFoundation
import Combine

@MainActor
public final class PokerSpeechParser: ObservableObject {
    public static let shared = PokerSpeechParser()

    @Published public var isRecording: Bool = false
    @Published public var liveTranscript: String = ""
    @Published public var errorMessage: String? = nil
    @Published public var speechAuthStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()

    public init() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    public func requestPermissions() async -> Bool {
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { authStatus in
                DispatchQueue.main.async {
                    self.speechAuthStatus = authStatus
                    if authStatus == .authorized {
                        if #available(iOS 17.0, *) {
                            AVAudioApplication.requestRecordPermission { granted in
                                DispatchQueue.main.async {
                                    continuation.resume(returning: granted)
                                }
                            }
                        } else {
                            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                                DispatchQueue.main.async {
                                    continuation.resume(returning: granted)
                                }
                            }
                        }
                    } else {
                        continuation.resume(returning: false)
                    }
                }
            }
        }
    }

    public func startRecording() throws {
        // Cancel any previous task
        if recognitionTask != nil {
            recognitionTask?.cancel()
            recognitionTask = nil
        }

        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest = recognitionRequest else {
            throw NSError(domain: "TableMate", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to create recognition request"])
        }
        recognitionRequest.shouldReportPartialResults = true

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            throw NSError(domain: "TableMate", code: 2, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer is currently not available"])
        }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            self.recognitionRequest?.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        self.liveTranscript = ""
        self.errorMessage = nil
        self.isRecording = true

        recognitionTask = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }

            if let result = result {
                self.liveTranscript = result.bestTranscription.formattedString
            }

            if error != nil || (result?.isFinal ?? false) {
                self.audioEngine.stop()
                inputNode.removeTap(onBus: 0)
                self.recognitionRequest = nil
                self.recognitionTask = nil
                self.isRecording = false
            }
        }
    }

    public func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
            recognitionRequest?.endAudio()
            isRecording = false
        }
    }

    // MARK: - NO-HANDS / ZERO VPIP RECOGNITION

    nonisolated public static func isNoHandsResponse(_ text: String) -> Bool {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return false }

        let exactMatches: Set<String> = [
            "0", "zero", "none", "nothing", "nada", "nope", "no", "nil", "zip", "zilch",
            "n/a", "na", "pass", "skip", "skipped", "blank", "empty",
            "0 hands", "zero hands", "no hands", "no hand", "no vpip", "0 vpip", "zero vpip",
            "no hands played", "0 hands played", "zero hands played",
            "folded", "folded all", "fold all", "folded everything", "all folds", "folded out",
            "folded all hands", "folded every hand", "card dead", "nothing played",
            "didn't play", "didnt play", "did not play", "didn't play any", "didnt play any",
            "did not play any", "didn't play a hand", "didnt play a hand",
            "didn't vpip", "didnt vpip", "did not vpip", "no action"
        ]
        if exactMatches.contains(cleaned) { return true }

        // Also catch full sentences like "Did not VPIP any hands last block"
        let negativeSubstrings = [
            "did not vpip", "didn't vpip", "didnt vpip", "no vpip", "0 vpip", "zero vpip",
            "not vpip", "no hands played", "0 hands played", "zero hands played",
            "did not play any", "didn't play any", "didnt play any", "folded all hands", "folded every hand"
        ]
        for sub in negativeSubstrings {
            if cleaned.contains(sub) { return true }
        }
        return false
    }

    // MARK: - BREAK / PAUSE KEYWORD RECOGNITION

    public struct BreakIntent: Sendable {
        public let durationMinutes: Int?
        public let originalText: String
    }

    nonisolated public static func parseBreakIntent(from rawText: String) -> BreakIntent? {
        let cleaned = rawText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !cleaned.isEmpty else { return nil }

        // Require an explicit break / pause / step-away intent keyword so normal poker hands never trigger a pause
        let breakTriggerPattern = #"\b(break|on break|take a break|taking a break|dinner break|food break|smoke break|bathroom break|restroom break|coffee break|pause|paused|pausing|brb|be right back|stepping away|step away|stepped away|back in)\b"#
        guard cleaned.range(of: breakTriggerPattern, options: .regularExpression) != nil else {
            return nil
        }

        // Guard: if the user is talking about "break even", that is not a session break
        if cleaned.contains("break even") || cleaned.contains("breakeven") {
            return nil
        }

        let duration = extractBreakDurationMinutes(from: cleaned)
        return BreakIntent(durationMinutes: duration, originalText: rawText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    nonisolated private static func extractBreakDurationMinutes(from lower: String) -> Int? {
        // Handle explicit hour phrases first
        if lower.contains("half an hour") || lower.contains("half hour") {
            return 30
        }
        if lower.range(of: #"\b(an|one|1)\s*hour\b"#, options: .regularExpression) != nil {
            return 60
        }
        if let hourRange = lower.range(of: #"\b(\d+)\s*(hours?|hrs?|hr)\b"#, options: .regularExpression) {
            let match = String(lower[hourRange])
            let digits = match.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if let hrs = Int(digits), hrs > 0 && hrs <= 4 {
                return hrs * 60
            }
        }

        // Handle explicit numeric minutes (e.g. "break for 10", "15 min break", "brb 5", "pause 20")
        if let numRange = lower.range(of: #"\b(\d{1,3})\b"#, options: .regularExpression) {
            let numStr = String(lower[numRange])
            if let mins = Int(numStr), mins >= 1 && mins <= 180 {
                return mins
            }
        }

        // Handle spoken English number words (longest multi-word matches first)
        let wordNumbers: [(String, Int)] = [
            ("forty five", 45), ("forty-five", 45),
            ("thirty five", 35), ("thirty-five", 35),
            ("twenty five", 25), ("twenty-five", 25),
            ("sixty", 60), ("fifty", 50), ("forty", 40), ("thirty", 30),
            ("twenty", 20), ("fifteen", 15), ("twelve", 12), ("ten", 10),
            ("nine", 9), ("eight", 8), ("seven", 7), ("six", 6),
            ("five", 5), ("four", 4), ("three", 3), ("two", 2),
            ("couple", 5), ("a few", 5), ("few", 5)
        ]
        for (word, mins) in wordNumbers {
            let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: word) + #"\b"#
            if lower.range(of: pattern, options: .regularExpression) != nil {
                return mins
            }
        }

        return nil
    }

    nonisolated public static func extractHeroPosition(from rawText: String) -> String? {
        let lower = rawText.lowercased()
        let checks: [(pattern: String, pos: String)] = [
            (#"\butg\+1\b|under the gun plus 1|utg plus one"#, "UTG+1"),
            (#"\butg\b|under the gun"#, "UTG"),
            (#"\bmp\b|middle position"#, "MP"),
            (#"\blj\b|lojack"#, "LJ"),
            (#"\bhj\b|hijack"#, "HJ"),
            (#"\bco\b|cutoff"#, "CO"),
            (#"\bbtn\b|\bbutton\b|\bdealer\b"#, "BTN"),
            (#"\bsb\b|small blind"#, "SB"),
            (#"\bbb\b|big blind"#, "BB")
        ]
        for (pattern, pos) in checks {
            if lower.range(of: pattern, options: .regularExpression) != nil {
                return pos
            }
        }
        return nil
    }

    // MARK: - GEMINI AI API INTEGRATION

    public static var geminiApiKey: String {
        get { UserDefaults.standard.string(forKey: "gemini_api_key") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "gemini_api_key") }
    }

    public static var geminiModel: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "gemini_model") ?? ""
            let deprecated: Set<String> = ["", "gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash", "gemini-3.5-flash"]
            if deprecated.contains(saved) {
                return "gemini-3.5-flash-lite"
            }
            return saved
        }
        set { UserDefaults.standard.set(newValue, forKey: "gemini_model") }
    }

    public static var geminiCustomPrompt: String {
        get { UserDefaults.standard.string(forKey: "gemini_custom_prompt") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "gemini_custom_prompt") }
    }

    public static var isGeminiConfigured: Bool {
        !geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private struct GeminiHandJSON: Decodable {
        let headline: String?
        let heroPosition: String?
        let villainPosition: String?
        let heroCards: String?
        let outcome: String?
        let potSize: Double?
        let profitLoss: Double?
        let effectiveStacks: String?
        let villainsDetail: String?
        let preflopAction: String?
        let flopAction: String?
        let turnAction: String?
        let riverAction: String?
        let handResult: String?
        let handNotes: String?
        let vpip: Bool?
        let pfr: Bool?
    }

    public static func testGeminiConnection() async -> (success: Bool, message: String) {
        let apiKey = geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            return (false, "Enter your Gemini API key first.")
        }
        let model = geminiModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            return (false, "Invalid Gemini endpoint URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": "Reply with OK"]]]
            ],
            "generationConfig": [
                "maxOutputTokens": 10
            ]
        ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                return (true, "Connected to \(model)!")
            } else {
                let errText = String(data: data, encoding: .utf8) ?? "Unknown error"
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let err = json["error"] as? [String: Any],
                   let msg = err["message"] as? String {
                    return (false, msg)
                }
                return (false, "HTTP error: \(errText.prefix(120))")
            }
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public static func parseWithGemini(
        _ rawText: String,
        gameContext: String = "$1/$2 NLH",
        venueContext: String = "Live Cash"
    ) async -> (hand: ParsedPokerHand, usedGemini: Bool, errorMessage: String?) {
        let fallback = parseRawTranscript(rawText)
        let apiKey = geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            return (fallback, false, nil)
        }

        let model = geminiModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            return (fallback, false, "Invalid Gemini URL")
        }

        let customInstructions = geminiCustomPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let extraRules = customInstructions.isEmpty ? "" : "\n\nUSER CUSTOM FORMATTING & POKER STYLE PREFERENCES:\n\(customInstructions)\n"

        let prompt = """
        You are an expert live No-Limit Hold'em poker hand history parser for the iOS app "Table Mate".
        Convert the player's raw voice dictation or shorthand note into a clean, accurate, structured JSON poker hand history.

        SESSION CONTEXT:
        - Game: \(gameContext)
        - Venue: \(venueContext)

        RULES:
        1. "Hero" always means the user/player dictating the hand.
        2. Use standard poker suit Unicode glyphs (♠, ♥, ♦, ♣) for heroCards and board cards (e.g. "K♠ J♠", "K♠ K♦", "A♥ 8♥").
           - If the user says shorthand like "KJs", use matching suits like "K♠ J♠". If "KK" or "AKo", use offsuit glyphs like "K♠ K♦".
        3. Positions must be one of: "UTG", "UTG+1", "MP", "LJ", "HJ", "CO", "BTN", "SB", "BB".
        4. VPIP & PFR rules (CRITICAL):
           - Set "pfr": true and "vpip": true if Hero voluntarily raises/bets preflop (open, opens, ISO, isolated, raise, 3-bet, 3!, 3 bet, 4-bet, 4!, squeeze, shove/jam preflop, hero bets preflop).
           - Set "vpip": true and "pfr": false if Hero calls, flats, limps, or defends preflop without raising.
           - Set "vpip": false and "pfr": false if Hero checked their Big Blind option for free or folded preflop.
        5. "outcome" must be strictly one of: "won", "lost", "whiffed", "wonPreflop".
           - "whiffed" means Hero entered the pot preflop, missed the flop, put $0 additional money in postflop, and gave up (technically a loss of the preflop investment, so profitLoss should be negative preflop amount if known).
           - "lost" means Hero put additional money in postflop and lost.
        6. Format each street cleanly ("PREFLOP", "FLOP", "TURN", "RIVER") with dollar signs for bets/raises. Leave unreached streets empty or "Not reached".
        7. Estimate potSize and profitLoss (positive for won, negative for lost/whiffed) accurately from the described bets if not explicitly stated.\(extraRules)

        Return ONLY valid JSON matching this exact schema (no markdown fences):
        {
          "headline": "Short punchy title e.g. CO K♠ J♠ open takes $85 pot",
          "heroPosition": "CO",
          "villainPosition": "BB",
          "heroCards": "K♠ J♠",
          "outcome": "won",
          "potSize": 85,
          "profitLoss": 45,
          "effectiveStacks": "$250",
          "villainsDetail": "BB – Stack $250",
          "preflopAction": "Hero (CO) opens to $12 / BB calls",
          "flopAction": "Flop – K♦ 7♠ 2♣\\nBB checks / Hero c-bets $15 / BB calls",
          "turnAction": "Turn – 4♥\\nBB checks / Hero bets $30 / BB folds",
          "riverAction": "River – Not reached",
          "handResult": "Hero takes down the $85 pot on the turn.",
          "handNotes": "Clean value line vs passive BB.",
          "vpip": true,
          "pfr": true
        }

        RAW PLAYER DICTATION:
        \"\"\"
        \(rawText)
        \"\"\"
        """

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "temperature": 0.1
            ]
        ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                var errMsg = "Gemini request failed"
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let err = json["error"] as? [String: Any],
                   let msg = err["message"] as? String {
                    errMsg = msg
                }
                return (fallback, false, errMsg)
            }

            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let candidates = root["candidates"] as? [[String: Any]],
                  let content = candidates.first?["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]],
                  var rawJsonText = parts.first?["text"] as? String else {
                return (fallback, false, "Unexpected Gemini response format")
            }

            // Strip any accidental markdown code fences
            rawJsonText = rawJsonText
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let jsonData = rawJsonText.data(using: .utf8) else {
                return (fallback, false, "Failed to read Gemini JSON")
            }

            let decoded = try JSONDecoder().decode(GeminiHandJSON.self, from: jsonData)
            let parsedOutcome = HandOutcome(rawValue: decoded.outcome ?? "") ?? fallback.outcome
            let isPfr = decoded.pfr ?? fallback.pfr
            let isVpip = isPfr ? true : (decoded.vpip ?? fallback.vpip)

            let result = ParsedPokerHand(
                headline: (decoded.headline?.isEmpty == false) ? decoded.headline! : fallback.headline,
                heroPosition: (decoded.heroPosition?.isEmpty == false) ? decoded.heroPosition! : fallback.heroPosition,
                villainPosition: (decoded.villainPosition?.isEmpty == false) ? decoded.villainPosition! : fallback.villainPosition,
                heroCards: (decoded.heroCards?.isEmpty == false) ? decoded.heroCards! : fallback.heroCards,
                outcome: parsedOutcome,
                potSize: decoded.potSize ?? fallback.potSize,
                profitLoss: decoded.profitLoss ?? fallback.profitLoss,
                effectiveStacks: (decoded.effectiveStacks?.isEmpty == false) ? decoded.effectiveStacks! : fallback.effectiveStacks,
                villainsDetail: (decoded.villainsDetail?.isEmpty == false) ? decoded.villainsDetail! : fallback.villainsDetail,
                preflopAction: (decoded.preflopAction?.isEmpty == false) ? decoded.preflopAction! : fallback.preflopAction,
                flopAction: decoded.flopAction ?? fallback.flopAction,
                turnAction: decoded.turnAction ?? fallback.turnAction,
                riverAction: decoded.riverAction ?? fallback.riverAction,
                handResult: (decoded.handResult?.isEmpty == false) ? decoded.handResult! : fallback.handResult,
                handNotes: (decoded.handNotes?.isEmpty == false) ? decoded.handNotes! : "Cleaned up with Gemini AI in Table Mate.",
                vpip: isVpip,
                pfr: isPfr
            )

            return (result, true, nil)
        } catch {
            return (fallback, false, error.localizedDescription)
        }
    }

    // MARK: - POKER RULE-BASED PARSER

    public struct ParsedPokerHand {
        public var headline: String
        public var heroPosition: String
        public var villainPosition: String
        public var heroCards: String
        public var outcome: HandOutcome
        public var potSize: Double?
        public var profitLoss: Double?
        public var effectiveStacks: String
        public var villainsDetail: String
        public var preflopAction: String
        public var flopAction: String
        public var turnAction: String
        public var riverAction: String
        public var handResult: String
        public var handNotes: String
        public var vpip: Bool
        public var pfr: Bool
    }

    public static func parseRawTranscript(_ rawText: String) -> ParsedPokerHand {
        var text = rawText.lowercased()
        // Normalize poker slang & symbols: "3!" / "3 !" / "3 bet" -> "3-bet", "4!" -> "4-bet"
        text = text.replacingOccurrences(of: "3!", with: " 3-bet ")
            .replacingOccurrences(of: "3 !", with: " 3-bet ")
            .replacingOccurrences(of: "3-!", with: " 3-bet ")
            .replacingOccurrences(of: "3 bet", with: " 3-bet ")
            .replacingOccurrences(of: "three bet", with: " 3-bet ")
            .replacingOccurrences(of: "three-bet", with: " 3-bet ")
            .replacingOccurrences(of: "threebet", with: " 3-bet ")
            .replacingOccurrences(of: "4!", with: " 4-bet ")
            .replacingOccurrences(of: "4 !", with: " 4-bet ")
            .replacingOccurrences(of: "4 bet", with: " 4-bet ")
            .replacingOccurrences(of: "four bet", with: " 4-bet ")

        // 1. Identify Hero Position (User / Self)
        let positions = ["utg+1", "utg", "mp", "lj", "hj", "co", "btn", "sb", "bb"]
        let detectedHeroPos = extractHeroPosition(from: rawText) ?? "CO"
        var detectedVillainPos = detectedHeroPos == "BB" ? "BTN" : "BB"

        // Identify villain position if explicitly stated
        for p in positions.reversed() {
            let upper = p.uppercased()
            if upper != detectedHeroPos && (text.contains("vs " + p) || text.contains("against " + p) || (p == "btn" && text.contains("vs button")) || (p == "bb" && text.contains("vs big blind"))) {
                detectedVillainPos = upper
                break
            }
        }

        // 2. Identify Hero Cards
        var detectedHeroCards = extractPokerCards(from: rawText)
        if detectedHeroCards.isEmpty {
            detectedHeroCards = "K♠ Q♥"
        }

        // 3. PFR (Pre-Flop Raise) & VPIP Rule Engine
        let pfrKeywords = [
            "open", "opens", "opened", "opening", "open raise", "open-raise", "open raised",
            "iso", "isolated", "isolates", "isolating", "isolation", "iso raise",
            "raise", "raised", "raises", "raising", "raise to", "raised to",
            "3-bet", "3bet", "3 bet", "3!", "three bet", "three-bet", "threebet", "3b",
            "4-bet", "4bet", "4 bet", "4!", "four bet", "four-bet", "fourbet", "4b",
            "squeeze", "squeezed", "squeezes", "squeezing",
            "shove pre", "shoved pre", "jammed pre", "jam pre", "all in pre", "all-in pre",
            "hero bet", "hero bets", "bets pre", "bet pre", "preflop bet", "pre flop bet", "pre-flop bet"
        ]

        var isPFR = false
        for kw in pfrKeywords {
            if text.contains(kw) {
                isPFR = true
                break
            }
        }

        // 4. Street Segmentation
        var preflopText = ""
        var flopText = ""
        var turnText = ""
        var riverText = ""

        let flopSplit = text.components(separatedBy: "flop")
        if flopSplit.count > 1 {
            preflopText = cleanSentence(flopSplit[0])
            let afterFlop = flopSplit[1]
            let turnSplit = afterFlop.components(separatedBy: "turn")
            if turnSplit.count > 1 {
                flopText = cleanSentence(turnSplit[0])
                let afterTurn = turnSplit[1]
                let riverSplit = afterTurn.components(separatedBy: "river")
                if riverSplit.count > 1 {
                    turnText = cleanSentence(riverSplit[0])
                    riverText = cleanSentence(riverSplit[1])
                } else {
                    turnText = cleanSentence(afterTurn)
                    riverText = "Not reached"
                }
            } else {
                flopText = cleanSentence(afterFlop)
            }
        } else {
            preflopText = cleanSentence(text)
        }

        // If hero bets in preflop or text mentions hero betting before flop
        if !isPFR {
            if preflopText.contains("bet") || preflopText.contains("bets") || text.contains("hero bet") || text.contains("hero bets") {
                isPFR = true
            }
        }

        var isVPIP = true
        if isPFR {
            isVPIP = true
        } else if text.contains("check my option") || text.contains("checked option") || text.contains("checked in big blind") || text.contains("free flop") || text.contains("walk") {
            isVPIP = false
        } else if text.contains("folded pre") || text.contains("fold preflop") {
            isVPIP = false
        }

        // Format street actions
        let flopCards = extractBoardCards(from: flopText)
        let turnCard = extractBoardCards(from: turnText)
        let riverCard = extractBoardCards(from: riverText)

        var defaultPreflop = "Hero (\(detectedHeroPos)) opens to $15 / \(detectedVillainPos) calls"
        if text.contains("iso") {
            defaultPreflop = "Limper / Hero (\(detectedHeroPos)) ISO raises to $20 / \(detectedVillainPos) calls"
        } else if text.contains("3-bet") || text.contains("3bet") || text.contains("3 bet") || text.contains("3!") {
            defaultPreflop = "\(detectedVillainPos) opens to $15 / Hero (\(detectedHeroPos)) 3-bets to $50 / \(detectedVillainPos) calls"
        } else if text.contains("4-bet") || text.contains("4bet") || text.contains("4!") {
            defaultPreflop = "Hero (\(detectedHeroPos)) opens to $15 / \(detectedVillainPos) 3-bets to $45 / Hero 4-bets to $110 / \(detectedVillainPos) calls"
        } else if text.contains("hero bet") || text.contains("hero bets") || text.contains("bet") || text.contains("bets") {
            defaultPreflop = "Hero (\(detectedHeroPos)) bets $15 / \(detectedVillainPos) calls"
        } else if !isPFR && isVPIP {
            defaultPreflop = "\(detectedVillainPos) raises to $12 / Hero (\(detectedHeroPos)) calls"
        }

        let formattedPreflop = formatStreetAction(preflopText, defaultText: defaultPreflop)
        let formattedFlop = flopText.isEmpty ? "" : "Flop\(flopCards.isEmpty ? "" : " – " + flopCards)\n" + formatStreetAction(flopText, defaultText: "Hero c-bets $20 / \(detectedVillainPos) calls")
        let formattedTurn = turnText.isEmpty ? "" : "Turn\(turnCard.isEmpty ? "" : " – " + turnCard)\n" + formatStreetAction(turnText, defaultText: "Hero bets $55 / \(detectedVillainPos) folds")
        let formattedRiver = riverText.isEmpty || riverText == "Not reached" ? "River – Not reached (pot scooped on turn)" : "River\(riverCard.isEmpty ? "" : " – " + riverCard)\n" + formatStreetAction(riverText, defaultText: "Hero bets $120 / \(detectedVillainPos) calls")

        // 5. Outcome & Pot Detection
        var outcome: HandOutcome = .won
        if text.contains("lost") || text.contains("loses") || text.contains("cooler") || text.contains("mucked") || text.contains("beats me") {
            outcome = .lost
        } else if text.contains("whiff") || text.contains("missed") || (text.contains("folded") && !text.contains("villain folded") && !text.contains("he folded")) {
            outcome = .whiffed
        } else if flopText.isEmpty && (text.contains("won") || text.contains("folds") || text.contains("takes down")) {
            outcome = .wonPreflop
        }

        // Detect Pot Size
        var pot: Double = 95
        if let match = text.range(of: #"\$?(\d{2,4})\s*(pot|dollars|\$)"#, options: .regularExpression) {
            let sub = String(text[match]).filter { "0123456789".contains($0) }
            if let p = Double(sub), p > 0 { pot = p }
        }

        // 6. Headline Generation
        var headline = "\(detectedHeroCards) from \(detectedHeroPos)"
        if text.contains("iso") {
            headline = "\(detectedHeroCards) ISO from \(detectedHeroPos)"
        } else if isPFR {
            headline = "\(detectedHeroCards) open from \(detectedHeroPos)"
        } else if text.contains("check-raise") || text.contains("check raise") {
            headline = "Check-raise on the turn takes the $\(Int(pot)) pot"
        } else if outcome == .lost {
            headline = "\(detectedHeroCards) cooler loses -$\(Int(pot / 2))"
        } else if outcome == .won {
            headline = "\(detectedHeroCards) wins $\(Int(pot)) pot from \(detectedHeroPos)"
        }

        let resultSummary = "Hero \(outcome == .won || outcome == .wonPreflop ? "takes down the $\(Int(pot)) pot" : (outcome == .lost ? "loses -$\(Int(pot / 2))" : "mucks hand"))."

        return ParsedPokerHand(
            headline: headline,
            heroPosition: detectedHeroPos,
            villainPosition: detectedVillainPos,
            heroCards: detectedHeroCards,
            outcome: outcome,
            potSize: pot,
            profitLoss: outcome == .won ? pot : (outcome == .lost ? -pot / 2 : 0),
            effectiveStacks: "$200",
            villainsDetail: "\(detectedVillainPos) – Stack Unknown",
            preflopAction: formattedPreflop,
            flopAction: formattedFlop,
            turnAction: formattedTurn,
            riverAction: formattedRiver,
            handResult: resultSummary,
            handNotes: "Dictated via voice in Table Mate.",
            vpip: isVPIP,
            pfr: isPFR
        )
    }

    private static func cleanSentence(_ str: String) -> String {
        str.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "is ", with: "")
            .replacingOccurrences(of: "came ", with: "")
            .replacingOccurrences(of: "was ", with: "")
    }

    private static func formatStreetAction(_ raw: String, defaultText: String) -> String {
        var cleaned = raw
        cleaned = cleaned
            .replacingOccurrences(of: "3!", with: "3-bet")
            .replacingOccurrences(of: "3 !", with: "3-bet")
            .replacingOccurrences(of: "4!", with: "4-bet")
            .replacingOccurrences(of: "4 !", with: "4-bet")
        cleaned = cleaned.replacingOccurrences(
            of: #"(\b(?:to|bets|bet|calls|call|raises|raise|raises to|raise to|check-raises to|check-raise to|3-bets to|3-bet to|c-bets|c-bet|cbets|cbet)\s+)(\d+)"#,
            with: "$1$$$2",
            options: .regularExpression
        )
        return cleaned.isEmpty ? defaultText : cleaned.capitalized
    }

    nonisolated private static func extractBoardCards(from text: String) -> String {
        var cards: [String] = []
        let ranks = ["ace": "A", "king": "K", "queen": "Q", "jack": "J", "ten": "T", "nine": "9", "eight": "8", "seven": "7", "six": "6", "five": "5", "four": "4", "three": "3", "two": "2", "deuce": "2"]
        let suits = ["spade": "♠", "heart": "♥", "diamond": "♦", "club": "♣"]

        let words = text.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        for i in 0..<words.count {
            let w = words[i].lowercased()
            if let rank = ranks[w] {
                var suit = "♠"
                if i + 2 < words.count && words[i + 1].lowercased() == "of" {
                    let next = words[i + 2].lowercased()
                    for (sKey, sGlyph) in suits {
                        if next.contains(sKey) { suit = sGlyph; break }
                    }
                }
                cards.append("\(rank)\(suit)")
            }
        }
        return cards.joined(separator: " ")
    }

    nonisolated public static func extractPokerCards(from text: String) -> String {
        let lower = text.lowercased()

        // 1. Check for standard poker notation shorthand (e.g. "KJs", "KK", "AKo", "ATs", "89o", "77", "67s")
        if let regex = try? NSRegularExpression(pattern: #"\b([akqjt2-9])([akqjt2-9])([so]?)\b"#, options: .caseInsensitive) {
            let originalNS = text as NSString
            let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: originalNS.length))
            for match in matches {
                let rawWord = originalNS.substring(with: match.range)
                // Avoid matching English preposition "at" unless capitalized ("AT") or suited/offsuit ("ATs"/"ATo")
                if rawWord == "at" || rawWord == "as" || rawWord == "to" {
                    continue
                }
                let r1 = originalNS.substring(with: match.range(at: 1)).uppercased()
                let r2 = originalNS.substring(with: match.range(at: 2)).uppercased()
                let suitType = match.range(at: 3).length > 0 ? originalNS.substring(with: match.range(at: 3)).lowercased() : ""

                if r1 == r2 {
                    return "\(r1)♠ \(r2)♦"
                } else if suitType == "s" || lower.contains("suited") {
                    return "\(r1)♠ \(r2)♠"
                } else {
                    return "\(r1)♠ \(r2)♦"
                }
            }
        }

        // 2. Spoken phrases for pocket pairs
        if lower.contains("pocket aces") || lower.contains("aces") { return "A♠ A♥" }
        if lower.contains("pocket kings") || lower.contains("kings") { return "K♠ K♦" }
        if lower.contains("pocket queens") || lower.contains("queens") { return "Q♠ Q♥" }
        if lower.contains("pocket jacks") || lower.contains("jacks") { return "J♠ J♦" }
        if lower.contains("pocket tens") || lower.contains("tens") { return "T♠ T♦" }
        if lower.contains("pocket eights") || lower.contains("eights") { return "8♠ 8♣" }
        if lower.contains("pocket sevens") || lower.contains("sevens") { return "7♠ 7♦" }

        // 3. Spoken two cards
        if lower.contains("king jack") || lower.contains("kj") {
            return lower.contains("suited") ? "K♠ J♠" : "K♠ J♦"
        }
        if lower.contains("ace king") || lower.contains("ak") {
            return lower.contains("suited") ? "A♠ K♠" : "A♠ K♦"
        }
        if lower.contains("king queen") || lower.contains("kq") {
            return lower.contains("suited") ? "K♥ Q♥" : "K♠ Q♦"
        }
        if lower.contains("ace queen") || lower.contains("aq") {
            return lower.contains("suited") ? "A♠ Q♠" : "A♠ Q♦"
        }
        if lower.contains("jack ten") || lower.contains("jt") {
            return lower.contains("suited") ? "J♠ T♠" : "J♠ T♦"
        }
        if lower.contains("ten nine") || lower.contains("t9") {
            return lower.contains("suited") ? "T♠ 9♠" : "T♠ 9♦"
        }
        if lower.contains("eight seven") || lower.contains("87") {
            return lower.contains("suited") ? "8♠ 7♠" : "8♠ 7♦"
        }
        if lower.contains("five four") || lower.contains("54") {
            return lower.contains("suited") ? "5♣ 4♦" : "5♠ 4♦"
        }

        // 4. Board fallback
        let board = extractBoardCards(from: text)
        let parts = board.components(separatedBy: " ")
        if parts.count >= 2 {
            return "\(parts[0]) \(parts[1])"
        }
        return ""
    }
}
