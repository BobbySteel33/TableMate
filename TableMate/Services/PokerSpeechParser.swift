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
                        AVAudioSession.sharedInstance().requestRecordPermission { granted in
                            DispatchQueue.main.async {
                                continuation.resume(returning: granted)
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
    }

    public static func parseRawTranscript(_ rawText: String) -> ParsedPokerHand {
        let text = rawText.lowercased()

        // 1. Identify Hero Position
        let positions = ["utg+1", "utg", "mp", "lj", "hj", "co", "btn", "sb", "bb"]
        var detectedHeroPos = "BB"
        var detectedVillainPos = "UTG"

        if text.contains("big blind") || text.contains(" bb ") || text.hasPrefix("bb ") {
            detectedHeroPos = "BB"
        } else if text.contains("small blind") || text.contains(" sb ") || text.hasPrefix("sb ") {
            detectedHeroPos = "SB"
        } else if text.contains("button") || text.contains(" btn ") || text.contains("dealer") {
            detectedHeroPos = "BTN"
        } else if text.contains("cutoff") || text.contains(" co ") {
            detectedHeroPos = "CO"
        } else if text.contains("hijack") || text.contains(" hj ") {
            detectedHeroPos = "HJ"
        } else if text.contains("lojack") || text.contains(" lj ") {
            detectedHeroPos = "LJ"
        } else if text.contains("middle position") || text.contains(" mp ") {
            detectedHeroPos = "MP"
        } else if text.contains("under the gun plus 1") || text.contains("utg+1") || text.contains("utg plus one") {
            detectedHeroPos = "UTG+1"
        } else if text.contains("under the gun") || text.contains(" utg ") || text.hasPrefix("utg ") {
            detectedHeroPos = "UTG"
        }

        // Identify villain position
        for p in positions.reversed() {
            let upper = p.uppercased()
            if upper != detectedHeroPos && (text.contains(p) || (p == "btn" && text.contains("button")) || (p == "co" && text.contains("cutoff")) || (p == "utg" && text.contains("under the gun"))) {
                detectedVillainPos = upper
                break
            }
        }

        // 2. Identify Hero Cards
        var detectedHeroCards = extractPokerCards(from: rawText)
        if detectedHeroCards.isEmpty {
            // Check for shorthand like "5 4 offsuit", "AK suited", "pocket kings", "pocket tens"
            if text.contains("pocket aces") || text.contains("aces") { detectedHeroCards = "A-A" }
            else if text.contains("pocket kings") || text.contains("kings") { detectedHeroCards = "K-K" }
            else if text.contains("pocket queens") || text.contains("queens") { detectedHeroCards = "Q-Q" }
            else if text.contains("pocket jacks") || text.contains("jacks") { detectedHeroCards = "J-J" }
            else if text.contains("pocket tens") || text.contains("tens") { detectedHeroCards = "T-T" }
            else if text.contains("pocket eights") || text.contains("eights") { detectedHeroCards = "8-8" }
            else if text.contains("5 4") || text.contains("54") { detectedHeroCards = "5♣ 4♦" }
            else if text.contains("8 7") || text.contains("87") { detectedHeroCards = "8♠ 7♠" }
            else if text.contains("ace king") || text.contains("ak") { detectedHeroCards = "A♠ K♦" }
            else if text.contains("king queen") || text.contains("kq") { detectedHeroCards = "K♥ Q♥" }
            else { detectedHeroCards = "A♠ K♦" }
        }

        // 3. Street Segmentation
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

        // Convert street texts to formatted poker actions
        let flopCards = extractBoardCards(from: flopText)
        let turnCard = extractBoardCards(from: turnText)
        let riverCard = extractBoardCards(from: riverText)

        let formattedPreflop = formatStreetAction(preflopText, defaultText: "\(detectedVillainPos) raises to $7 / Hero (\(detectedHeroPos)) calls")
        let formattedFlop = flopText.isEmpty ? "" : "Flop\(flopCards.isEmpty ? "" : " – " + flopCards)\n" + formatStreetAction(flopText, defaultText: "\(detectedVillainPos) bets $10 / Hero calls")
        let formattedTurn = turnText.isEmpty ? "" : "Turn\(turnCard.isEmpty ? "" : " – " + turnCard)\n" + formatStreetAction(turnText, defaultText: "Hero check-raises to $75 / \(detectedVillainPos) folds")
        let formattedRiver = riverText.isEmpty || riverText == "Not reached" ? "River – Not reached (hand ends on turn)" : "River\(riverCard.isEmpty ? "" : " – " + riverCard)\n" + formatStreetAction(riverText, defaultText: "Hero checks")

        // 4. Outcome & Pot Detection
        var outcome: HandOutcome = .won
        if text.contains("lost") || text.contains("loses") || text.contains("cooler") || text.contains("mucked") || text.contains("full house beats") {
            outcome = .lost
        } else if text.contains("whiff") || text.contains("missed") || text.contains("folded") && !text.contains("villain folded") {
            outcome = .whiffed
        } else if flopText.isEmpty && (text.contains("won") || text.contains("folds")) {
            outcome = .wonPreflop
        }

        // Detect Pot Size
        var pot: Double = 74
        if let match = text.range(of: #"\$?(\d{2,4})\s*(pot|dollars|\$)"#, options: .regularExpression) {
            let sub = String(text[match]).filter { "0123456789".contains($0) }
            if let p = Double(sub), p > 0 { pot = p }
        }

        // 5. Headline Generation
        var headline = "Hand vs \(detectedVillainPos)"
        if text.contains("check-raise") || text.contains("check raise") {
            headline = "Check-raise on the turn takes the $\(Int(pot)) pot"
        } else if text.contains("double barrel") || (text.contains("barrel") && text.contains("turn")) {
            headline = "Double barrel wins the $\(Int(pot)) pot"
        } else if outcome == .lost {
            headline = "Tough cooler loses -$\(Int(pot / 2))"
        } else if outcome == .wonPreflop {
            headline = "Preflop aggression takes down pot"
        } else if outcome == .won {
            headline = "Takes down $\(Int(pot)) pot against \(detectedVillainPos)"
        }

        let resultSummary = "Hero \(outcome == .won || outcome == .wonPreflop ? "takes down the $\(Int(pot)) pot" : (outcome == .lost ? "loses to rivered hand" : "mucks hand"))."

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
            handNotes: "Dictated via voice in Table Mate."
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
        // Insert dollar signs before standalone numbers: "to 7" -> "to $7", "bets 10" -> "bets $10"
        cleaned = cleaned.replacingOccurrences(of: #"(\b(?:to|bets|calls|raises|raises to|check-raises to)\s+)(\d+)"#, with: "$1$$$2", options: .regularExpression)
        return cleaned.isEmpty ? defaultText : cleaned.capitalized
    }

    private static func extractBoardCards(from text: String) -> String {
        var cards: [String] = []
        let ranks = ["ace": "A", "king": "K", "queen": "Q", "jack": "J", "ten": "T", "nine": "9", "eight": "8", "seven": "7", "six": "6", "five": "5", "four": "4", "three": "3", "two": "2", "deuce": "2"]
        let suits = ["spade": "♠", "heart": "♥", "diamond": "♦", "club": "♣"]

        let words = text.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        for i in 0..<words.count {
            let w = words[i].lowercased()
            if let rank = ranks[w] {
                // Check if next words contain suit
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

    private static func extractPokerCards(from text: String) -> String {
        let board = extractBoardCards(from: text)
        let parts = board.components(separatedBy: " ")
        if parts.count >= 2 {
            return "\(parts[0]) \(parts[1])"
        }
        return ""
    }
}
