import React, { useState, useEffect } from 'react';
import { HandRecord, Session } from '../types/poker';
import { parseHandHistoryFile, parseZipArchive, TableSizeOption } from '../utils/handHistoryParser';
import { parseSpokenHandWithGemini } from '../utils/geminiHandParser';
import { AppSettings } from '../utils/storage';
import { Upload, FileText, Archive, CheckCircle, AlertCircle, X, Sparkles, Loader2 } from 'lucide-react';

interface HandImporterModalProps {
  isOpen: boolean;
  onClose: () => void;
  onImportComplete: (hands: HandRecord[], session: Session, isExistingSession?: boolean, rawText?: string) => void;
  sessions?: Session[];
  defaultSessionId?: string | null;
  settings?: AppSettings;
}

export const HandImporterModal: React.FC<HandImporterModalProps> = ({
  isOpen,
  onClose,
  onImportComplete,
  sessions = [],
  defaultSessionId = null,
  settings
}) => {
  const [pasteText, setPasteText] = useState('');
  const [targetSessionId, setTargetSessionId] = useState<string>(defaultSessionId || '__NEW__');
  const [sessionName, setSessionName] = useState('');
  const [venue, setVenue] = useState('PokerStars');
  const [tableSizeChoice, setTableSizeChoice] = useState<TableSizeOption>('auto');
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [isProcessing, setIsProcessing] = useState(false);

  useEffect(() => {
    if (isOpen) {
      setTargetSessionId(defaultSessionId || '__NEW__');
      setStatusMessage(null);
      setErrorMessage(null);
    }
  }, [isOpen, defaultSessionId]);

  if (!isOpen) return null;

  const defaultLiveTableSize = settings?.defaultLiveTableSize || '8-max';
  const parseOpts = { tableSizeOverride: tableSizeChoice, defaultLiveTableSize };
  const selectedExistingSession =
    targetSessionId !== '__NEW__' ? sessions.find(s => s.id === targetSessionId) || null : null;

  const attachHandsToTarget = (
    rawHands: HandRecord[],
    fallbackSession: Session
  ): { hands: HandRecord[]; session: Session; isExisting: boolean } => {
    if (!selectedExistingSession) {
      return { hands: rawHands, session: fallbackSession, isExisting: false };
    }
    const isTmSession =
      selectedExistingSession.id.startsWith('tm_session_') ||
      selectedExistingSession.source === 'tablemate';

    const attachedHands: HandRecord[] = rawHands.map((h, idx) => ({
      ...h,
      id: `${h.id}_${Date.now()}_${idx}`,
      sessionId: selectedExistingSession.id,
      sessionName: selectedExistingSession.name,
      room: selectedExistingSession.room || h.room,
      date: selectedExistingSession.date || h.date,
      tags: isTmSession
        ? Array.from(new Set(['Table Mate', ...(h.tags || [])]))
        : h.tags
    }));

    const updatedSession: Session = {
      ...selectedExistingSession,
      handCount: (selectedExistingSession.handCount || 0) + attachedHands.length
    };
    return { hands: attachedHands, session: updatedSession, isExisting: true };
  };

  // Handle file drop or selection
  const handleFileUpload = async (files: FileList | null) => {
    if (!files || files.length === 0) return;
    setIsProcessing(true);
    setErrorMessage(null);
    setStatusMessage(null);

    const file = files[0];

    try {
      if (file.name.endsWith('.zip')) {
        setStatusMessage(`Unpacking ZIP archive: ${file.name}...`);
        const sessionResults = await parseZipArchive(file, parseOpts);
        if (sessionResults.length === 0) {
          setErrorMessage('No valid .txt hand history files found inside ZIP archive.');
          setIsProcessing(false);
          return;
        }

        const allHands: HandRecord[] = [];
        let combinedNetBB = 0;
        let combinedNetUSD = 0;

        for (const res of sessionResults) {
          allHands.push(...res.hands);
          combinedNetBB += res.session.netResultBB;
          combinedNetUSD += res.session.netResultUSD;
        }

        const masterSession: Session = {
          id: `zip_session_${Date.now()}`,
          name: sessionName || file.name.replace('.zip', ''),
          date: new Date().toISOString().split('T')[0],
          room: venue,
          stakes: sessionResults[0].session.stakes || '$1/$2',
          handCount: allHands.length,
          netResultBB: Math.round(combinedNetBB * 10) / 10,
          netResultUSD: Math.round(combinedNetUSD * 100) / 100
        };

        const finalPkg = attachHandsToTarget(allHands, masterSession);
        setStatusMessage(`Successfully parsed ${finalPkg.hands.length} hands!`);
        setTimeout(() => {
          onImportComplete(finalPkg.hands, finalPkg.session, finalPkg.isExisting);
          onClose();
        }, 600);
      } else {
        const text = await file.text();
        const effectiveVenue = selectedExistingSession?.room || venue;
        const parsed = parseHandHistoryFile(text, sessionName || file.name, effectiveVenue, parseOpts);
        if (parsed.hands.length === 0) {
          setErrorMessage('Could not detect any valid hands in file. Check format.');
          setIsProcessing(false);
          return;
        }

        const finalPkg = attachHandsToTarget(parsed.hands, parsed.session);
        setStatusMessage(
          `Imported ${finalPkg.hands.length} hand${finalPkg.hands.length > 1 ? 's' : ''} into ${finalPkg.session.name}!`
        );
        setTimeout(() => {
          onImportComplete(finalPkg.hands, finalPkg.session, finalPkg.isExisting, text);
          onClose();
        }, 500);
      }
    } catch (err: any) {
      console.error(err);
      setErrorMessage(`Error parsing file: ${err.message || 'Unknown error'}`);
    } finally {
      setIsProcessing(false);
    }
  };

  // Handle raw text paste (standard offline parser: PokerStars + Live Cash Shorthand)
  const handlePasteImport = () => {
    if (!pasteText.trim()) {
      setErrorMessage('Please paste hand history text.');
      return;
    }

    setIsProcessing(true);
    setErrorMessage(null);

    try {
      const effectiveVenue = selectedExistingSession?.room || venue;
      const parsed = parseHandHistoryFile(pasteText, sessionName || 'Pasted Session', effectiveVenue, parseOpts);
      if (parsed.hands.length === 0) {
        setErrorMessage('Could not detect valid hands in pasted text. Please verify formatting or try Smart AI Parse.');
        setIsProcessing(false);
        return;
      }

      const finalPkg = attachHandsToTarget(parsed.hands, parsed.session);
      setStatusMessage(
        `Added ${finalPkg.hands.length} hand${finalPkg.hands.length > 1 ? 's' : ''} to ${finalPkg.session.name}!`
      );
      setTimeout(() => {
        onImportComplete(finalPkg.hands, finalPkg.session, finalPkg.isExisting, pasteText);
        setPasteText('');
        onClose();
      }, 450);
    } catch (err: any) {
      setErrorMessage(`Parse error: ${err.message}`);
    } finally {
      setIsProcessing(false);
    }
  };

  // Optional Gemini AI smart parser for any freeform / non-standard personal shorthand
  const handleSmartAIImport = async () => {
    if (!pasteText.trim()) {
      setErrorMessage('Please paste hand history or shorthand notes first.');
      return;
    }
    if (!settings?.geminiApiKey?.trim()) {
      setErrorMessage('Add your Gemini API key in Settings (or AI Voice Mode) to use Smart AI Parse.');
      return;
    }

    setIsProcessing(true);
    setErrorMessage(null);
    setStatusMessage('Parsing custom shorthand with Gemini AI...');

    try {
      const { hand, modelUsed } = await parseSpokenHandWithGemini(
        pasteText,
        settings.geminiApiKey,
        settings.geminiModel,
        settings.geminiCustomPrompt,
        tableSizeChoice,
        defaultLiveTableSize
      );
      if (selectedExistingSession) {
        hand.room = selectedExistingSession.room;
      } else if (venue && venue !== 'PokerStars') {
        hand.room = venue;
      }
      const sId = `ai_import_${Date.now()}`;
      const sName = sessionName || 'AI Imported Session';
      hand.sessionId = sId;
      hand.sessionName = sName;

      const newSession: Session = {
        id: sId,
        name: sName,
        date: hand.date,
        room: hand.room,
        stakes: hand.stakes,
        handCount: 1,
        netResultBB: hand.netResultBB,
        netResultUSD: hand.netResult
      };

      const finalPkg = attachHandsToTarget([hand], newSession);
      setStatusMessage(`Parsed with ${modelUsed}! Adding to ${finalPkg.session.name}...`);
      setTimeout(() => {
        onImportComplete(finalPkg.hands, finalPkg.session, finalPkg.isExisting, pasteText);
        setPasteText('');
        onClose();
      }, 400);
    } catch (err: any) {
      setStatusMessage(null);
      setErrorMessage(err?.message || 'Smart AI parse failed.');
    } finally {
      setIsProcessing(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 backdrop-blur-sm p-4 animate-in fade-in duration-150">
      <div className="relative w-full max-w-2xl bg-[#12141A] border border-[#262B36] rounded-2xl shadow-2xl flex flex-col overflow-hidden text-gray-200">
        
        {/* Top Header */}
        <div className="flex items-center justify-between px-6 py-4 border-b border-[#222631] bg-[#161820]">
          <div className="flex items-center space-x-2.5">
            <div className="p-1.5 rounded-lg bg-primary/20 text-primary">
              <Upload className="w-4 h-4" />
            </div>
            <div>
              <h2 className="text-sm font-bold text-white">Import Hand Histories & Sessions</h2>
              <p className="text-[11px] text-gray-400">Add to an existing session or start a new one (Live Cash logs, PokerStars .txt, or .zip)</p>
            </div>
          </div>

          <button onClick={onClose} className="p-1 text-gray-400 hover:text-white rounded-lg hover:bg-[#222631] transition">
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Form Body */}
        <div className="p-6 space-y-4 overflow-y-auto max-h-[80vh]">

          {/* Target Session Picker */}
          <div>
            <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block mb-1">
              Save Into Session
            </label>
            <select
              value={targetSessionId}
              onChange={e => setTargetSessionId(e.target.value)}
              className="w-full bg-[#161922] border border-primary/50 rounded-lg px-3 py-2 text-xs font-semibold text-white focus:outline-none focus:border-primary"
            >
              <option value="__NEW__">+ Create New Session</option>
              {sessions.map(s => (
                <option key={s.id} value={s.id}>
                  {s.date} · {s.name} ({s.room} · {s.stakes})
                </option>
              ))}
            </select>
          </div>
          
          {/* Session Metadata Controls (shown when creating a new session) */}
          {!selectedExistingSession && (
            <div className="grid grid-cols-2 gap-4">
              <div>
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block mb-1">
                  New Session Name (Optional)
                </label>
                <input
                  type="text"
                  placeholder="e.g. Seminole $1/$2 Saturday Grind"
                  value={sessionName}
                  onChange={e => setSessionName(e.target.value)}
                  className="w-full bg-[#161922] border border-[#2B303E] rounded-lg px-3 py-2 text-xs text-white placeholder-gray-500 focus:outline-none focus:border-primary"
                />
              </div>

              <div>
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block mb-1">
                  Venue / Room
                </label>
                <select
                  value={venue}
                  onChange={e => setVenue(e.target.value)}
                  className="w-full bg-[#161922] border border-[#2B303E] rounded-lg px-3 py-2 text-xs text-white focus:outline-none focus:border-primary"
                >
                  <option value="PokerStars">PokerStars Online</option>
                  <option value="Seminole Hard Rock Hollywood">Seminole Hard Rock Hollywood</option>
                  <option value="PBKC (Palm Beach Kennel Club)">PBKC (Palm Beach Kennel Club)</option>
                  <option value="Borgata Hotel Casino">Borgata Hotel Casino</option>
                  <option value="Bellagio Las Vegas">Bellagio Las Vegas</option>
                  <option value="Live Cash Game">General Live Cash Game</option>
                </select>
              </div>
            </div>
          )}

          {/* Table Size Selector */}
          <div className="flex flex-wrap items-center justify-between gap-2 bg-[#161922] border border-[#252B39] rounded-xl px-3.5 py-2">
            <span className="text-[11px] font-bold uppercase tracking-wider text-gray-400">
              Table Size
            </span>
            <div className="flex items-center bg-[#0F1117] p-0.5 rounded-lg border border-[#262C3B] text-[11px]">
              {(['auto', '6-max', '7-max', '8-max', '9-max'] as TableSizeOption[]).map(opt => (
                <button
                  key={opt}
                  type="button"
                  onClick={() => setTableSizeChoice(opt)}
                  className={`px-2.5 py-1 rounded-md font-mono font-bold transition ${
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

          {/* Drag & Drop File Zone */}
          <div
            onDragOver={e => e.preventDefault()}
            onDrop={e => {
              e.preventDefault();
              handleFileUpload(e.dataTransfer.files);
            }}
            className="border-2 border-dashed border-[#2F3545] hover:border-primary rounded-xl p-6 text-center bg-[#151720]/60 hover:bg-[#1A1D27] transition cursor-pointer flex flex-col items-center justify-center space-y-2 group"
          >
            <div className="p-3 rounded-full bg-[#1E2330] group-hover:bg-primary/20 text-gray-400 group-hover:text-primary transition">
              <Archive className="w-6 h-6" />
            </div>
            <div className="text-xs font-semibold text-white">
              Drag & drop PokerStars <span className="text-primary font-mono">.txt</span> or <span className="text-primary font-mono">.zip</span> archive here
            </div>
            <p className="text-[11px] text-gray-400">or click to browse from your computer</p>
            <input
              type="file"
              accept=".txt,.zip,.log,.hh"
              onChange={e => handleFileUpload(e.target.files)}
              className="hidden"
              id="fileInput"
            />
            <label
              htmlFor="fileInput"
              className="mt-2 px-3 py-1.5 bg-[#252A38] hover:bg-[#303648] text-gray-200 text-xs font-semibold rounded-lg cursor-pointer transition border border-[#384055]"
            >
              Select File
            </label>
          </div>

          {/* Or Paste Raw Text */}
          <div>
            <div className="flex justify-between items-center mb-1">
              <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400">
                Or Paste Hand History Text
              </label>
              <button
                onClick={() => {
                  setPasteText(`PokerStars Hand #24091823: Hold'em No Limit ($1.00/$2.00 USD) - 2026/07/02 21:00:00 ET
Table 'Alathfar' 9-max Seat #1 is the button
Seat 1: Button ($200.00 in chips)
Seat 2: SmallBlind ($200.00 in chips)
Seat 3: BigBlind ($200.00 in chips)
Seat 4: Hero ($200.00 in chips)
SmallBlind: posts small blind $1.00
BigBlind: posts big blind $2.00
*** HOLE CARDS ***
Dealt to Hero [Ah Kd]
Hero: raises $4.00 to $6.00
Button: calls $6.00
SmallBlind: folds
BigBlind: folds
*** FLOP *** [Kh 8c 4s]
Hero: bets $8.00
Button: calls $8.00
*** TURN *** [Kh 8c 4s] [7d]
Hero: bets $20.00
Button: calls $20.00
*** RIVER *** [Kh 8c 4s 7d] [2s]
Hero: bets $45.00
Button: calls $45.00
*** SHOW DOWN ***
Hero: shows [Ah Kd] (a pair of Kings)
Button: mucks hand
Hero collected $161.00 from pot`);
                }}
                className="text-[10px] text-primary hover:underline"
              >
                Insert Sample PokerStars Hand
              </button>
            </div>
            <textarea
              rows={6}
              value={pasteText}
              onChange={e => setPasteText(e.target.value)}
              placeholder="Paste raw PokerStars text or live hand logs here..."
              className="w-full bg-[#12141C] border border-[#2B303E] rounded-xl p-3 text-xs text-white font-mono placeholder-gray-500 focus:outline-none focus:border-primary resize-none"
            />
          </div>

          {/* Messages */}
          {statusMessage && (
            <div className="p-3 bg-emerald-950/60 border border-emerald-600/50 rounded-lg flex items-center space-x-2 text-xs text-emerald-300">
              <CheckCircle className="w-4 h-4 shrink-0" />
              <span>{statusMessage}</span>
            </div>
          )}

          {errorMessage && (
            <div className="p-3 bg-red-950/60 border border-red-600/50 rounded-lg flex items-center space-x-2 text-xs text-red-300">
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{errorMessage}</span>
            </div>
          )}

        </div>

        {/* Bottom Actions */}
        <div className="px-6 py-4 border-t border-[#222631] bg-[#161820] flex items-center justify-between">
          <span className="text-[11px] text-gray-500">All data persists locally in your browser (IndexedDB)</span>
          <div className="flex items-center space-x-2">
            <button
              onClick={onClose}
              className="px-4 py-2 bg-[#222734] hover:bg-[#2B3142] text-gray-300 hover:text-white text-xs font-semibold rounded-lg transition"
            >
              Cancel
            </button>
            {settings?.geminiApiKey?.trim() && (
              <button
                onClick={handleSmartAIImport}
                disabled={isProcessing || !pasteText.trim()}
                title="Use Gemini AI to parse any unstructured or custom personal shorthand"
                className="flex items-center space-x-1.5 px-4 py-2 bg-amber-500/20 hover:bg-amber-500/30 border border-amber-500/50 disabled:opacity-50 text-amber-300 text-xs font-bold rounded-lg transition"
              >
                {isProcessing ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Sparkles className="w-3.5 h-3.5" />
                )}
                <span>Smart AI Parse</span>
              </button>
            )}
            <button
              onClick={handlePasteImport}
              disabled={isProcessing || !pasteText.trim()}
              className="px-5 py-2 bg-primary hover:bg-primary-hover disabled:opacity-50 text-white text-xs font-bold rounded-lg transition shadow-lg shadow-orange-950/40"
            >
              {isProcessing ? 'Importing...' : 'Parse & Import'}
            </button>
          </div>
        </div>

      </div>
    </div>
  );
};
