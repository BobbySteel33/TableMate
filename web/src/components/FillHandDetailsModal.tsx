import React, { useState, useEffect, useRef } from 'react';
import { HandRecord } from '../types/poker';
import { AppSettings } from '../utils/storage';
import { parseSingleHand, TableSizeOption } from '../utils/handHistoryParser';
import {
  GEMINI_MODELS,
  normalizeGeminiModel,
  testGeminiConnection,
  parseSpokenHandWithGemini
} from '../utils/geminiHandParser';
import { CardView } from './CardView';
import { ManualHandEditor } from './ManualHandEditor';
import { isHandMissingDetails } from '../utils/supabaseTableMateSync';
import {
  X,
  ClipboardPaste,
  Mic,
  MicOff,
  Sparkles,
  CheckCircle2,
  AlertCircle,
  Loader2,
  Key,
  Eye,
  EyeOff,
  Wand2,
  Save,
  Play,
  FileText,
  Sliders
} from 'lucide-react';

interface FillHandDetailsModalProps {
  hand: HandRecord | null;
  isOpen: boolean;
  onClose: () => void;
  settings: AppSettings;
  onUpdateSettings: (newSettings: AppSettings) => void;
  onSaveEnrichedHand: (updatedHand: HandRecord, rawSourceText: string, launchReplayer: boolean) => Promise<void>;
}

export const FillHandDetailsModal: React.FC<FillHandDetailsModalProps> = ({
  hand,
  isOpen,
  onClose,
  settings,
  onUpdateSettings,
  onSaveEnrichedHand
}) => {
  const [activeTab, setActiveTab] = useState<'manual' | 'paste' | 'voice'>('manual');
  const [tableSizeChoice, setTableSizeChoice] = useState<TableSizeOption>('auto');

  // Manual Editor live draft state
  const [manualDraftHand, setManualDraftHand] = useState<HandRecord | null>(null);
  const [manualCanonicalText, setManualCanonicalText] = useState('');
  const [manualError, setManualError] = useState<string | null>(null);

  // Paste Hand History tab state
  const [pastedText, setPastedText] = useState('');
  const [pasteError, setPasteError] = useState<string | null>(null);

  // AI Voice / Gemini tab state
  const [transcript, setTranscript] = useState('');
  const [interimText, setInterimText] = useState('');
  const [isRecording, setIsRecording] = useState(false);
  const [micError, setMicError] = useState<string | null>(null);
  const [isParsingAI, setIsParsingAI] = useState(false);
  const [aiError, setAiError] = useState<string | null>(null);

  // Inline Gemini key drawer
  const [showKeyConfig, setShowKeyConfig] = useState(!settings.geminiApiKey?.trim());
  const [keyInput, setKeyInput] = useState(settings.geminiApiKey || '');
  const [modelInput, setModelInput] = useState(normalizeGeminiModel(settings.geminiModel));
  const [showKeyText, setShowKeyText] = useState(false);
  const [isTestingKey, setIsTestingKey] = useState(false);
  const [keyStatus, setKeyStatus] = useState<{ ok: boolean; msg: string } | null>(null);

  // Shared preview & saving state
  const [previewHand, setPreviewHand] = useState<HandRecord | null>(null);
  const [previewSourceText, setPreviewSourceText] = useState('');
  const [previewMethod, setPreviewMethod] = useState<string>('');
  const [isSaving, setIsSaving] = useState(false);

  const recognitionRef = useRef<any>(null);
  const isRecordingRef = useRef(false);

  useEffect(() => {
    if (isOpen && hand) {
      setActiveTab(isHandMissingDetails(hand) ? 'paste' : 'manual');
      setTableSizeChoice('auto');
      setManualDraftHand(hand);
      setManualCanonicalText('');
      setManualError(null);
      setPastedText('');
      setPasteError(null);
      setTranscript('');
      setInterimText('');
      setMicError(null);
      setAiError(null);
      setPreviewHand(null);
      setPreviewSourceText('');
      setPreviewMethod('');
      setKeyInput(settings.geminiApiKey || '');
      setModelInput(normalizeGeminiModel(settings.geminiModel));
      setShowKeyConfig(!settings.geminiApiKey?.trim());
      setKeyStatus(null);
    } else {
      stopRecording();
    }
  }, [isOpen, hand?.id, settings.geminiApiKey, settings.geminiModel]);

  useEffect(() => {
    return () => {
      stopRecording();
    };
  }, []);

  const stopRecording = () => {
    isRecordingRef.current = false;
    setIsRecording(false);
    setInterimText('');
    if (recognitionRef.current) {
      try {
        recognitionRef.current.onend = null;
        recognitionRef.current.stop();
      } catch {}
      recognitionRef.current = null;
    }
  };

  const startRecording = () => {
    setMicError(null);
    const SpeechRecognitionAPI =
      (window as any).SpeechRecognition || (window as any).webkitSpeechRecognition;

    if (!SpeechRecognitionAPI) {
      setMicError('Live microphone dictation is not supported in this browser. Type or paste your spoken hand description below.');
      return;
    }

    try {
      const recognition = new SpeechRecognitionAPI();
      recognition.lang = 'en-US';
      recognition.continuous = true;
      recognition.interimResults = true;

      recognition.onstart = () => {
        isRecordingRef.current = true;
        setIsRecording(true);
      };

      recognition.onresult = (event: any) => {
        let finalChunk = '';
        let interimChunk = '';
        for (let i = event.resultIndex; i < event.results.length; i++) {
          const res = event.results[i];
          if (res.isFinal) {
            finalChunk += res[0].transcript;
          } else {
            interimChunk += res[0].transcript;
          }
        }
        if (finalChunk.trim()) {
          setTranscript(prev => {
            const sep = prev.trim() ? ' ' : '';
            return `${prev.trim()}${sep}${finalChunk.trim()}`;
          });
        }
        setInterimText(interimChunk);
      };

      recognition.onerror = (event: any) => {
        if (event.error === 'not-allowed' || event.error === 'service-not-allowed') {
          setMicError('Microphone permission was blocked. Allow mic access in your browser address bar.');
          stopRecording();
        } else if (event.error !== 'no-speech' && event.error !== 'aborted') {
          setMicError(`Speech recognition error: ${event.error}`);
        }
      };

      recognition.onend = () => {
        if (isRecordingRef.current) {
          try {
            recognition.start();
          } catch {
            stopRecording();
          }
        } else {
          setIsRecording(false);
          setInterimText('');
        }
      };

      recognitionRef.current = recognition;
      recognition.start();
    } catch (err: any) {
      setMicError(err?.message || 'Could not start microphone.');
      stopRecording();
    }
  };

  if (!isOpen || !hand) return null;

  const originalTagLine =
    hand.notes.split('\n')[0]?.replace(/^Table Mate Log:\s*/i, '') || `${hand.heroPosition} hand`;

  const mergeParsedIntoExistingHand = (parsed: HandRecord, sourceText: string): HandRecord => {
    const cleanedExistingTags = (hand.tags || []).filter(
      t => t !== 'Quick Log' && t !== 'No Cards Logged' && t !== 'Needs Details'
    );
    const mergedTags = Array.from(
      new Set([...cleanedExistingTags, ...(parsed.tags || []), 'Detailed Log', 'Full History'])
    );

    const existingFirstLine = hand.notes
      .split('\n')
      .find(l => l.startsWith('Table Mate Log:'));
    const combinedNotes = [
      existingFirstLine || '',
      parsed.notes || ''
    ]
      .filter(Boolean)
      .join('\n');

    return {
      ...parsed,
      id: hand.id,
      handNumber: hand.handNumber || parsed.handNumber,
      sessionId: hand.sessionId,
      sessionName: hand.sessionName,
      date: hand.date,
      room: hand.room || parsed.room,
      vpip: true,
      pfr: parsed.pfr ?? hand.pfr,
      threeBet: parsed.threeBet ?? hand.threeBet,
      tags: mergedTags,
      notes: combinedNotes || sourceText,
      villainRanges: hand.villainRanges || parsed.villainRanges,
      analyzed: hand.analyzed,
      score: hand.score ?? parsed.score,
      needsDetails: false
    };
  };

  const defaultLiveTableSize = settings.defaultLiveTableSize || '8-max';

  const handleParsePastedHand = () => {
    setPasteError(null);
    const clean = pastedText.trim();
    if (!clean) {
      setPasteError('Paste a single hand history above first.');
      return;
    }

    try {
      const parsed = parseSingleHand(
        clean,
        hand.sessionId,
        hand.sessionName,
        1,
        hand.room || 'Live Cash',
        { tableSizeOverride: tableSizeChoice, defaultLiveTableSize }
      );
      if (!parsed || !parsed.players || parsed.players.length < 2 || !parsed.actions || parsed.actions.length < 2) {
        setPasteError(
          'Could not parse enough street actions from that text. Try pasting a Live Cash / PokerStars hand history, or switch to the AI Voice / Dictate tab to parse natural language!'
        );
        return;
      }
      const merged = mergeParsedIntoExistingHand(parsed, clean);
      setPreviewHand(merged);
      setPreviewSourceText(clean);
      setPreviewMethod('Single Hand Parser');
    } catch (err: any) {
      setPasteError(err?.message || 'Failed to parse hand history.');
    }
  };

  const handleSaveAndTestGeminiKey = async () => {
    const updated: AppSettings = {
      ...settings,
      geminiApiKey: keyInput.trim(),
      geminiModel: modelInput
    };
    onUpdateSettings(updated);
    setIsTestingKey(true);
    setKeyStatus(null);
    const res = await testGeminiConnection(keyInput.trim(), modelInput);
    setIsTestingKey(false);
    setKeyStatus({ ok: res.success, msg: res.message });
    if (res.success) {
      setShowKeyConfig(false);
    }
  };

  const handleParseWithGemini = async () => {
    stopRecording();
    setAiError(null);
    const cleanTranscript = `${transcript} ${interimText}`.trim();
    if (!cleanTranscript) {
      setAiError('Speak or type the hand details first.');
      return;
    }

    const activeKey = (keyInput || settings.geminiApiKey || '').trim();
    if (!activeKey) {
      setShowKeyConfig(true);
      setAiError('Enter your Gemini API key below to parse hands with AI.');
      return;
    }

    if (activeKey !== settings.geminiApiKey || modelInput !== settings.geminiModel) {
      onUpdateSettings({
        ...settings,
        geminiApiKey: activeKey,
        geminiModel: modelInput
      });
    }

    setIsParsingAI(true);
    try {
      const heroCardDesc = `${hand.heroCards[0].rank}${hand.heroCards[0].suit} ${hand.heroCards[1].rank}${hand.heroCards[1].suit}`;
      const contextHint = [
        settings.geminiCustomPrompt || '',
        `Context from existing Table Mate quick-log: Venue="${hand.room}", Stakes="${hand.stakes}", Hero Position="${hand.heroPosition}", Hero Cards="${heroCardDesc}", Shorthand Log="${originalTagLine}", Effective Stack=$${Math.round(hand.effectiveStack)}. Use this context for any details not re-stated in the transcript, but prioritize explicit details in the user's transcript.`
      ]
        .filter(Boolean)
        .join('\n');

      const { hand: parsed, modelUsed } = await parseSpokenHandWithGemini(
        cleanTranscript,
        activeKey,
        modelInput,
        contextHint,
        tableSizeChoice,
        defaultLiveTableSize
      );

      const merged = mergeParsedIntoExistingHand(parsed, cleanTranscript);
      setPreviewHand(merged);
      setPreviewSourceText(cleanTranscript);
      setPreviewMethod(`Gemini AI (${modelUsed})`);
    } catch (err: any) {
      setAiError(err?.message || 'Gemini failed to parse this hand.');
    } finally {
      setIsParsingAI(false);
    }
  };

  const canSaveManual = activeTab === 'manual' && Boolean(manualDraftHand) && !manualError;
  const canSaveActive = activeTab === 'manual' ? canSaveManual : Boolean(previewHand);
  const handMissing = isHandMissingDetails(hand);

  const handleCommitEnrichedHand = async (launchReplayer: boolean) => {
    const handToSave = activeTab === 'manual' ? manualDraftHand : previewHand;
    const sourceToSave = activeTab === 'manual' ? manualCanonicalText : previewSourceText;
    if (!handToSave || (activeTab === 'manual' && manualError)) return;
    setIsSaving(true);
    try {
      await onSaveEnrichedHand(handToSave, sourceToSave, launchReplayer);
      onClose();
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 backdrop-blur-sm p-4 animate-in fade-in duration-150">
      <div className="relative w-full max-w-4xl max-h-[92vh] bg-[#12141B] border border-amber-500/40 rounded-2xl shadow-2xl flex flex-col overflow-hidden text-gray-200">
        {/* Header */}
        <div className="flex items-center justify-between px-6 py-4 border-b border-[#222631] bg-[#161922] shrink-0">
          <div className="flex items-center space-x-3">
            <div className="w-9 h-9 rounded-xl bg-amber-500/15 border border-amber-500/40 flex items-center justify-center text-amber-400">
              <FileText className="w-4 h-4" />
            </div>
            <div>
              <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
                <span>{handMissing ? 'Fill In Full Hand Details' : 'Edit Hand Details'}</span>
                <span className="text-[10px] font-bold uppercase px-2 py-0.5 rounded bg-amber-500/15 text-amber-300 border border-amber-500/30">
                  {hand.room} · {hand.stakes}
                </span>
              </h2>
              <p className="text-[11px] text-gray-400">
                Tweak stacks, cards, or actions directly — or replace via Paste Parser or AI Voice
              </p>
            </div>
          </div>
          <button
            onClick={() => {
              stopRecording();
              onClose();
            }}
            className="p-1.5 text-gray-400 hover:text-white rounded-lg hover:bg-[#222631] transition"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Existing Quick-Log Context Strip */}
        <div className="px-6 py-3 bg-[#151822] border-b border-[#202533] flex flex-wrap items-center justify-between gap-2 text-xs">
          <div className="flex items-center space-x-2.5">
            <span className="text-[10px] font-bold uppercase tracking-wider text-gray-400">Current Log:</span>
            <div className="flex space-x-1">
              <CardView card={hand.heroCards[0]} size="xs" fourColorDeck={settings.fourColorDeck} />
              <CardView card={hand.heroCards[1]} size="xs" fourColorDeck={settings.fourColorDeck} />
            </div>
            <span className="font-mono font-bold text-primary">{hand.heroPosition}</span>
            <span className="text-gray-300 truncate max-w-sm">"{originalTagLine}"</span>
          </div>
          <span className="text-[11px] font-mono text-gray-400">{hand.date}</span>
        </div>

        {/* Mode Tabs & Table Size Pill Bar */}
        <div className="px-6 pt-4 pb-2 space-y-2.5 shrink-0">
          <div className="grid grid-cols-3 gap-2">
            <button
              onClick={() => {
                stopRecording();
                setActiveTab('manual');
              }}
              className={`flex items-center justify-center space-x-2 py-2.5 px-3 rounded-xl text-xs font-bold border transition ${
                activeTab === 'manual'
                  ? 'bg-emerald-500/15 border-emerald-500 text-emerald-300'
                  : 'bg-[#171A24] border-[#262C3B] text-gray-400 hover:text-white'
              }`}
            >
              <Sliders className="w-4 h-4 shrink-0" />
              <span className="truncate">Edit Manually</span>
            </button>

            <button
              onClick={() => {
                stopRecording();
                setActiveTab('paste');
              }}
              className={`flex items-center justify-center space-x-2 py-2.5 px-3 rounded-xl text-xs font-bold border transition ${
                activeTab === 'paste'
                  ? 'bg-primary/15 border-primary text-primary'
                  : 'bg-[#171A24] border-[#262C3B] text-gray-400 hover:text-white'
              }`}
            >
              <ClipboardPaste className="w-4 h-4 shrink-0" />
              <span className="truncate">Paste Hand History</span>
            </button>

            <button
              onClick={() => setActiveTab('voice')}
              className={`flex items-center justify-center space-x-2 py-2.5 px-3 rounded-xl text-xs font-bold border transition ${
                activeTab === 'voice'
                  ? 'bg-amber-500/15 border-amber-500 text-amber-300'
                  : 'bg-[#171A24] border-[#262C3B] text-gray-400 hover:text-white'
              }`}
            >
              <Mic className="w-4 h-4 shrink-0" />
              <span className="truncate">Talk / Dictate (AI)</span>
            </button>
          </div>

          {activeTab !== 'manual' && (
            <div className="flex flex-wrap items-center justify-between gap-2 bg-[#161923] border border-[#252B39] rounded-xl px-3.5 py-1.5">
              <span className="text-[10.5px] font-bold uppercase tracking-wider text-gray-400">
                Table Size
              </span>
              <div className="flex items-center bg-[#0F1117] p-0.5 rounded-lg border border-[#262C3B] text-[11px]">
                {(['auto', '6-max', '7-max', '8-max', '9-max'] as TableSizeOption[]).map(opt => (
                  <button
                    key={opt}
                    type="button"
                    onClick={() => setTableSizeChoice(opt)}
                    className={`px-2.5 py-0.5 rounded-md font-mono font-bold transition ${
                      tableSizeChoice === opt
                        ? 'bg-primary text-white shadow-sm'
                        : 'text-gray-400 hover:text-white'
                    }`}
                  >
                    {opt === 'auto' ? `Auto (${defaultLiveTableSize})` : opt}
                  </button>
                ))}
              </div>
            </div>
          )}
        </div>

        {/* Body */}
        <div className="p-6 pt-3 space-y-4 overflow-y-auto flex-1">
          {activeTab === 'manual' ? (
            <>
              <ManualHandEditor
                hand={hand}
                fourColorDeck={settings.fourColorDeck}
                onDraftChange={(updated, canonical, err) => {
                  setManualDraftHand(updated);
                  setManualCanonicalText(canonical);
                  setManualError(err);
                }}
              />
              {manualError && (
                <div className="flex items-start space-x-2 px-3.5 py-2.5 rounded-xl bg-rose-500/10 border border-rose-500/30 text-xs text-rose-300">
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-rose-400" />
                  <span>{manualError}</span>
                </div>
              )}
            </>
          ) : activeTab === 'paste' ? (
            <div className="space-y-3">
              <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                Paste Live Cash or PokerStars Hand History
              </label>
              <textarea
                rows={7}
                value={pastedText}
                onChange={e => setPastedText(e.target.value)}
                placeholder={`Paste a single hand history here (Live Cash log, Gemini output, or PokerStars format)...\n\nExample:\n$1/$2 – Live Cash (WTSD +$101)\nCO / K♠ K♥ / $200\nPreflop: UTG limps / Hero raises to $10 / BB calls\nFlop ($21) – Q♠ 8♦ 3♣\nBB checks / Hero bets $12 / BB calls...`}
                className="w-full bg-[#0E1016] border border-[#282F40] rounded-xl p-3.5 text-xs font-mono text-white placeholder-gray-600 focus:outline-none focus:border-primary resize-y"
              />

              {pasteError && (
                <div className="flex items-start space-x-2 px-3.5 py-2.5 rounded-xl bg-rose-500/10 border border-rose-500/30 text-xs text-rose-300">
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-rose-400" />
                  <span>{pasteError}</span>
                </div>
              )}

              <div className="flex justify-end">
                <button
                  type="button"
                  onClick={handleParsePastedHand}
                  className="flex items-center space-x-2 px-4 py-2 rounded-xl bg-primary hover:bg-orange-600 text-white text-xs font-bold shadow-lg transition"
                >
                  <Wand2 className="w-3.5 h-3.5" />
                  <span>Parse Single Hand</span>
                </button>
              </div>
            </div>
          ) : (
            <div className="space-y-3.5">
              {/* Collapsible Gemini API Key Config */}
              <div className="bg-[#161923] border border-[#262D3E] rounded-xl p-3">
                <div className="flex items-center justify-between">
                  <div className="flex items-center space-x-2 text-xs">
                    <Key className="w-3.5 h-3.5 text-amber-400" />
                    <span className="font-bold text-white">Gemini AI API</span>
                    {settings.geminiApiKey?.trim() ? (
                      <span className="text-[10px] font-bold px-2 py-0.5 rounded bg-emerald-500/15 text-emerald-400">
                        Connected ({normalizeGeminiModel(settings.geminiModel)})
                      </span>
                    ) : (
                      <span className="text-[10px] font-bold px-2 py-0.5 rounded bg-amber-500/15 text-amber-300">
                        API Key Needed
                      </span>
                    )}
                  </div>
                  <button
                    type="button"
                    onClick={() => setShowKeyConfig(prev => !prev)}
                    className="text-[11px] font-semibold text-sky-400 hover:underline"
                  >
                    {showKeyConfig ? 'Hide Key' : 'Configure Key'}
                  </button>
                </div>

                {showKeyConfig && (
                  <div className="mt-3 pt-3 border-t border-[#242A3A] space-y-2.5">
                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                      <div className="relative">
                        <input
                          type={showKeyText ? 'text' : 'password'}
                          value={keyInput}
                          onChange={e => setKeyInput(e.target.value)}
                          placeholder="Paste Gemini API key (AIza...)"
                          className="w-full bg-[#0E1016] border border-[#2A3142] rounded-lg pl-3 pr-9 py-2 text-xs font-mono text-white placeholder-gray-500 focus:outline-none focus:border-amber-400"
                        />
                        <button
                          type="button"
                          onClick={() => setShowKeyText(prev => !prev)}
                          className="absolute right-2.5 top-2 text-gray-400 hover:text-white"
                        >
                          {showKeyText ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                        </button>
                      </div>
                      <select
                        value={modelInput}
                        onChange={e => setModelInput(e.target.value)}
                        className="bg-[#0E1016] border border-[#2A3142] rounded-lg px-3 py-2 text-xs text-white focus:outline-none focus:border-amber-400"
                      >
                        {GEMINI_MODELS.map(m => (
                          <option key={m.id} value={m.id}>
                            {m.label}
                          </option>
                        ))}
                      </select>
                    </div>
                    <div className="flex items-center justify-between">
                      <div className="text-[11px]">
                        {keyStatus ? (
                          <span className={keyStatus.ok ? 'text-emerald-400 font-semibold' : 'text-rose-400 font-semibold'}>
                            {keyStatus.msg}
                          </span>
                        ) : (
                          <a
                            href="https://aistudio.google.com/apikey"
                            target="_blank"
                            rel="noreferrer"
                            className="text-sky-400 hover:underline"
                          >
                            Get a Gemini API key →
                          </a>
                        )}
                      </div>
                      <button
                        type="button"
                        disabled={isTestingKey}
                        onClick={handleSaveAndTestGeminiKey}
                        className="px-3 py-1.5 rounded-lg bg-[#23293A] hover:bg-[#2E364D] text-xs font-bold text-white transition"
                      >
                        {isTestingKey ? 'Testing...' : 'Save & Test Key'}
                      </button>
                    </div>
                  </div>
                )}
              </div>

              {/* Microphone Controls + Transcript Box */}
              <div className="flex items-center justify-between">
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400">
                  Speak or Type the Full Hand Action
                </label>
                <button
                  type="button"
                  onClick={() => (isRecording ? stopRecording() : startRecording())}
                  className={`flex items-center space-x-2 px-3.5 py-1.5 rounded-xl text-xs font-bold transition ${
                    isRecording
                      ? 'bg-rose-600 hover:bg-rose-700 text-white animate-pulse'
                      : 'bg-amber-500/20 hover:bg-amber-500/30 text-amber-300 border border-amber-500/40'
                  }`}
                >
                  {isRecording ? <MicOff className="w-3.5 h-3.5" /> : <Mic className="w-3.5 h-3.5" />}
                  <span>{isRecording ? 'Stop Recording' : 'Start Voice Dictation'}</span>
                </button>
              </div>

              <textarea
                rows={5}
                value={interimText ? `${transcript}${transcript ? ' ' : ''}${interimText}` : transcript}
                onChange={e => {
                  setInterimText('');
                  setTranscript(e.target.value);
                }}
                placeholder="Example: Two limpers to me in cutoff with Ace Queen of spades, I iso to 18, button and big blind call. Flop comes Queen of hearts, 7 of spades, 2 of spades. Checks to me, I bet 25, button raises to 75..."
                className="w-full bg-[#0E1016] border border-[#282F40] rounded-xl p-3.5 text-xs text-white placeholder-gray-600 focus:outline-none focus:border-amber-400 resize-y"
              />

              {micError && (
                <div className="flex items-start space-x-2 px-3 py-2 rounded-xl bg-amber-500/10 border border-amber-500/30 text-xs text-amber-300">
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
                  <span>{micError}</span>
                </div>
              )}

              {aiError && (
                <div className="flex items-start space-x-2 px-3.5 py-2.5 rounded-xl bg-rose-500/10 border border-rose-500/30 text-xs text-rose-300">
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-rose-400" />
                  <span>{aiError}</span>
                </div>
              )}

              <div className="flex justify-end">
                <button
                  type="button"
                  disabled={isParsingAI}
                  onClick={handleParseWithGemini}
                  className="flex items-center space-x-2 px-4 py-2 rounded-xl bg-gradient-to-r from-amber-500 to-orange-600 hover:from-amber-400 hover:to-orange-500 text-white text-xs font-bold shadow-lg transition disabled:opacity-60"
                >
                  {isParsingAI ? (
                    <Loader2 className="w-3.5 h-3.5 animate-spin" />
                  ) : (
                    <Sparkles className="w-3.5 h-3.5" />
                  )}
                  <span>{isParsingAI ? 'Parsing with Gemini AI...' : 'Build Full Hand with Gemini AI'}</span>
                </button>
              </div>
            </div>
          )}

          {/* Parsed Preview Card */}
          {activeTab !== 'manual' && previewHand && (
            <div className="bg-emerald-950/20 border border-emerald-500/40 rounded-2xl p-4 space-y-3 animate-in fade-in">
              <div className="flex items-center justify-between">
                <div className="flex items-center space-x-2 text-emerald-400">
                  <CheckCircle2 className="w-4 h-4" />
                  <span className="text-xs font-extrabold uppercase tracking-wider">
                    Full Hand Ready ({previewMethod})
                  </span>
                </div>
                <span className="text-[11px] font-mono text-gray-400">
                  {previewHand.actions.length} actions · Pot ${Math.round(previewHand.totalPot)}
                </span>
              </div>

              <div className="flex flex-wrap items-center gap-4 text-xs">
                <div className="flex items-center space-x-2">
                  <span className="text-gray-400">Hero ({previewHand.heroPosition}):</span>
                  <div className="flex space-x-1">
                    <CardView card={previewHand.heroCards[0]} size="xs" fourColorDeck={settings.fourColorDeck} />
                    <CardView card={previewHand.heroCards[1]} size="xs" fourColorDeck={settings.fourColorDeck} />
                  </div>
                </div>

                {previewHand.board.length > 0 && (
                  <div className="flex items-center space-x-2">
                    <span className="text-gray-400">Board:</span>
                    <div className="flex space-x-1">
                      {previewHand.board.map((c, idx) => (
                        <CardView key={idx} card={c} size="xs" fourColorDeck={settings.fourColorDeck} />
                      ))}
                    </div>
                  </div>
                )}

                <span
                  className={`font-mono font-bold ${
                    previewHand.netResult >= 0 ? 'text-emerald-400' : 'text-rose-400'
                  }`}
                >
                  {previewHand.netResult >= 0 ? `+$${previewHand.netResult}` : `-$${Math.abs(previewHand.netResult)}`}
                </span>
              </div>

              <div className="text-[11px] text-gray-300 bg-[#0E1016] border border-[#222838] rounded-xl p-2.5 max-h-28 overflow-y-auto space-y-1 font-mono">
                {previewHand.actions.map(a => (
                  <div key={a.id} className="truncate">
                    <span className="text-gray-500 uppercase mr-2">[{a.street}]</span>
                    <span>{a.description}</span>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="px-6 py-4 border-t border-[#222631] bg-[#161922] flex items-center justify-between shrink-0">
          <button
            type="button"
            onClick={() => {
              stopRecording();
              onClose();
            }}
            className="px-4 py-2 rounded-xl bg-[#202533] hover:bg-[#2A3042] text-xs font-semibold text-gray-300 hover:text-white transition"
          >
            Cancel
          </button>

          <div className="flex items-center space-x-2.5">
            <button
              type="button"
              disabled={!canSaveActive || isSaving}
              onClick={() => handleCommitEnrichedHand(false)}
              className="flex items-center space-x-1.5 px-4 py-2 rounded-xl bg-[#22293A] hover:bg-[#2C354B] border border-[#343F5A] text-xs font-bold text-white transition disabled:opacity-40"
            >
              <Save className="w-3.5 h-3.5 text-emerald-400" />
              <span>{isSaving ? 'Saving...' : activeTab === 'manual' ? 'Save Changes' : 'Save Details'}</span>
            </button>

            <button
              type="button"
              disabled={!canSaveActive || isSaving}
              onClick={() => handleCommitEnrichedHand(true)}
              className="flex items-center space-x-1.5 px-4 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-bold text-white shadow-lg transition disabled:opacity-40"
            >
              <Play className="w-3.5 h-3.5 fill-white" />
              <span>Save & Open in Replayer</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
