import React, { useState, useEffect, useRef, useMemo } from 'react';
import {
  HandRecord,
  Session,
  TableMateCheckIn,
  Position,
  Card,
  Rank,
  Suit,
  Player,
  TableSize,
  PotType
} from '../types/poker';
import {
  Radio,
  Play,
  Pause,
  Square,
  Send,
  Mic,
  MicOff,
  Plus,
  CheckCircle2,
  Clock,
  Coffee,
  Smile,
  Eye,
  EyeOff,
  Type,
  ShieldCheck,
  Cloud,
  CloudOff,
  Sparkles,
  ArrowRight,
  X
} from 'lucide-react';
import { SupabaseAuthSession } from '../utils/supabaseAuth';

export type LiveHandOutcome = 'won' | 'wonPreflop' | 'whiffed' | 'lost';

interface PendingHandItem {
  id: string;
  rawText: string;
  position: Position;
  cards: [Card, Card];
  cardsLabel: string;
  vpip: boolean;
  pfr: boolean;
  threeBet: boolean;
}

interface ChatEntry {
  id: string;
  sender: 'user' | 'bot';
  text: string;
  timestamp: string;
  badge?: string;
}

interface PersistedLiveState {
  session: Session;
  tableSize: TableSize;
  checkInIntervalMinutes: number;
  status: 'active' | 'paused';
  startedAtMs: number;
  pausedAtMs: number | null;
  totalPausedMs: number;
  breakEndMs: number | null;
  showBreakRestartPrompt: boolean;
  lastCheckInNumber: number;
  dueCheckInNumber: number | null;
  chatLog: ChatEntry[];
  loggedHandIds: string[];
  vpipCount: number;
  pfrCount: number;
  wonCount: number;
  lostCount: number;
  whiffedCount: number;
  wonPreflopCount: number;
}

interface LiveSessionPWAViewProps {
  defaultTableSize: TableSize;
  authSession: SupabaseAuthSession | null;
  onOpenAuthModal: () => void;
  onUpsertLiveSession: (session: Session) => Promise<void>;
  onLogLiveHand: (hand: HandRecord, session: Session, rawText: string) => Promise<void>;
  onLogCheckIn: (sessionId: string, checkIn: TableMateCheckIn, updatedSession: Session) => Promise<void>;
  onOpenSessionInLibrary: (sessionId: string) => void;
  onOpenDashboard: () => void;
}

const ACTIVE_SESSION_STORAGE_KEY = 'tablemate_pwa_active_live_session_v1';
const CHAT_PREFS_KEY = 'tablemate_pwa_chat_prefs_v1';

const POSITIVE_MOODS = ['Feeling Good', 'Focused / Sharp', 'Patient / Calm'];
const ALERT_MOODS = ['Bored / Restless', 'Tilted / Frustrated', 'Fatigued / Tired'];

const TABLE_ORDERS: Record<TableSize, Position[]> = {
  '6-max': ['BTN', 'SB', 'BB', 'UTG', 'HJ', 'CO'],
  '7-max': ['BTN', 'SB', 'BB', 'UTG', 'LJ', 'HJ', 'CO'],
  '8-max': ['BTN', 'SB', 'BB', 'UTG', 'UTG+1', 'LJ', 'HJ', 'CO'],
  '9-max': ['BTN', 'SB', 'BB', 'UTG', 'UTG+1', 'UTG+2', 'LJ', 'HJ', 'CO']
};

function generateUUID(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, c => {
    const r = (Math.random() * 16) | 0;
    const v = c === 'x' ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}

// ============================================================================
// POKER SHORTHAND PARSER (Ported from Table Mate iOS PokerSpeechParser.swift)
// ============================================================================

const NO_HANDS_EXACT = new Set([
  '0', 'zero', 'none', 'nothing', 'nada', 'nope', 'no', 'nil', 'zip', 'zilch',
  'n/a', 'na', 'pass', 'skip', 'skipped', 'blank', 'empty',
  '0 hands', 'zero hands', 'no hands', 'no hand', 'no vpip', '0 vpip', 'zero vpip',
  'no hands played', '0 hands played', 'zero hands played',
  'folded', 'folded all', 'fold all', 'folded everything', 'all folds', 'folded out',
  'folded all hands', 'folded every hand', 'card dead', 'nothing played',
  "didn't play", 'didnt play', 'did not play', "didn't play any", 'didnt play any',
  'did not play any', "didn't play a hand", 'didnt play a hand',
  "didn't vpip", 'didnt vpip', 'did not vpip', 'no action'
]);

const NO_HANDS_SUBSTRINGS = [
  'did not vpip', "didn't vpip", 'didnt vpip', 'no vpip', '0 vpip', 'zero vpip',
  'not vpip', 'no hands played', '0 hands played', 'zero hands played',
  'did not play any', "didn't play any", 'didnt play any', 'folded all hands', 'folded every hand'
];

function isNoHandsResponse(text: string): boolean {
  const cleaned = text.trim().toLowerCase().replace(/^[.,!?;:-]+|[.,!?;:-]+$/g, '').trim();
  if (!cleaned) return false;
  if (NO_HANDS_EXACT.has(cleaned)) return true;
  return NO_HANDS_SUBSTRINGS.some(sub => cleaned.includes(sub));
}

function parseBreakIntent(rawText: string): { durationMinutes: number | null; originalText: string } | null {
  const cleaned = rawText.trim().toLowerCase();
  if (!cleaned) return null;
  if (cleaned.includes('break even') || cleaned.includes('breakeven')) return null;

  const breakTrigger =
    /\b(break|on break|take a break|taking a break|dinner break|food break|smoke break|bathroom break|restroom break|coffee break|pause|paused|pausing|brb|be right back|stepping away|step away|stepped away|back in)\b/i;
  if (!breakTrigger.test(cleaned)) return null;

  let duration: number | null = null;
  if (cleaned.includes('half an hour') || cleaned.includes('half hour')) {
    duration = 30;
  } else if (/\b(an|one|1)\s*hour\b/i.test(cleaned)) {
    duration = 60;
  } else {
    const hrMatch = cleaned.match(/\b(\d+)\s*(hours?|hrs?|hr)\b/i);
    if (hrMatch) {
      const hrs = parseInt(hrMatch[1], 10);
      if (hrs > 0 && hrs <= 4) duration = hrs * 60;
    }
  }

  if (duration === null) {
    const numMatch = cleaned.match(/\b(\d{1,3})\b/);
    if (numMatch) {
      const mins = parseInt(numMatch[1], 10);
      if (mins >= 1 && mins <= 180) duration = mins;
    }
  }

  if (duration === null) {
    const wordNumbers: [string, number][] = [
      ['forty five', 45], ['forty-five', 45],
      ['thirty five', 35], ['thirty-five', 35],
      ['twenty five', 25], ['twenty-five', 25],
      ['sixty', 60], ['fifty', 50], ['forty', 40], ['thirty', 30],
      ['twenty', 20], ['fifteen', 15], ['twelve', 12], ['ten', 10],
      ['nine', 9], ['eight', 8], ['seven', 7], ['six', 6],
      ['five', 5], ['four', 4], ['three', 3], ['two', 2],
      ['couple', 5], ['a few', 5], ['few', 5]
    ];
    for (const [word, mins] of wordNumbers) {
      const re = new RegExp(`\\b${word.replace('-', '\\-')}\\b`, 'i');
      if (re.test(cleaned)) {
        duration = mins;
        break;
      }
    }
  }

  return { durationMinutes: duration, originalText: rawText.trim() };
}

function extractPositionFromShorthand(text: string): Position {
  const lower = text.toLowerCase();
  const checks: [RegExp, Position][] = [
    [/\butg\+2\b|under the gun plus 2|utg plus two/i, 'UTG+2'],
    [/\butg\+1\b|under the gun plus 1|utg plus one/i, 'UTG+1'],
    [/\butg\b|under the gun/i, 'UTG'],
    [/\bmp\b|middle position/i, 'UTG+2'],
    [/\blj\b|lojack/i, 'LJ'],
    [/\bhj\b|hijack/i, 'HJ'],
    [/\bco\b|cutoff|cut off/i, 'CO'],
    [/\bbtn\b|\bbutton\b|\bdealer\b/i, 'BTN'],
    [/\bsb\b|small blind/i, 'SB'],
    [/\bbb\b|big blind/i, 'BB']
  ];
  for (const [re, pos] of checks) {
    if (re.test(lower)) return pos;
  }
  return 'BTN';
}

function normalizeRankChar(ch: string): Rank | null {
  const up = ch.toUpperCase();
  if (up === '1' || up === 'T') return 'T';
  if (['A', 'K', 'Q', 'J', 'T', '9', '8', '7', '6', '5', '4', '3', '2'].includes(up)) {
    return up as Rank;
  }
  return null;
}

function suitFromChar(ch: string): Suit | null {
  if (ch === 's' || ch === '♠') return 's';
  if (ch === 'h' || ch === '♥') return 'h';
  if (ch === 'd' || ch === '♦') return 'd';
  if (ch === 'c' || ch === '♣') return 'c';
  return null;
}

function extractCardsFromShorthand(text: string): { cards: [Card, Card]; label: string } {
  const clean = text.replace(/10/g, 'T').replace(/\uFE0F/g, '');

  // 1. Explicit 2-card notation like "AsKs", "Ad Qd", "9♥ 9♦"
  const exactRegex = /(?<![A-Za-z0-9])([AKQJT2-9])([shdc♠♥♦♣])\s*([AKQJT2-9])([shdc♠♥♦♣])(?![A-Za-z0-9])/gi;
  const exactMatch = exactRegex.exec(clean);
  if (exactMatch) {
    const r1 = normalizeRankChar(exactMatch[1]);
    const s1 = suitFromChar(exactMatch[2].toLowerCase());
    const r2 = normalizeRankChar(exactMatch[3]);
    const s2 = suitFromChar(exactMatch[4].toLowerCase());
    if (r1 && s1 && r2 && s2) {
      return {
        cards: [{ rank: r1, suit: s1 }, { rank: r2, suit: s2 }],
        label: `${r1}${s1} ${r2}${s2}`
      };
    }
  }

  // 2. Standard poker shorthand like "AKs", "KJo", "KK", "99", "AQ", "T9s"
  const shortRegex = /(?<![A-Za-z0-9])([AKQJT2-9])([AKQJT2-9])([so])?(?![A-Za-z0-9])/g;
  let m: RegExpExecArray | null;
  while ((m = shortRegex.exec(clean)) !== null) {
    const r1 = normalizeRankChar(m[1]);
    const r2 = normalizeRankChar(m[2]);
    const qualifier = m[3]?.toLowerCase();
    if (!r1 || !r2) continue;
    // Skip two pure digits unless it's a pocket pair (e.g. "99", "77") or explicitly suited/offsuit ("98s")
    if (/\d/.test(r1) && /\d/.test(r2) && r1 !== r2 && !qualifier) continue;
    const isPair = r1 === r2;
    const isSuited = qualifier === 's' && !isPair;
    const c1: Card = { rank: r1, suit: 's' };
    const c2: Card = { rank: r2, suit: isSuited ? 's' : 'h' };
    return {
      cards: [c1, c2],
      label: `${r1}${r2}${isPair ? '' : qualifier || ''}`
    };
  }

  // 3. Fallback default placeholder cards (marked Quick Log so user can edit later)
  return {
    cards: [{ rank: 'A', suit: 's' }, { rank: 'K', suit: 'd' }],
    label: 'Quick Log'
  };
}

function detectPreflopStats(text: string): { vpip: boolean; pfr: boolean; threeBet: boolean } {
  const lower = text.toLowerCase();

  // Check if Hero folded or only checked BB (non-VPIP)
  if (/\b(bb\s+check|checked?\s+(my\s+)?bb|walk)\b/i.test(lower) && !/\b(raise|open|iso|bet|3\s*-?bet|3!|call)\b/i.test(lower)) {
    return { vpip: false, pfr: false, threeBet: false };
  }

  const isThreeBet =
    /\b(3\s*-?\s*bet|3b|3!|three\s*-?\s*bet|4\s*-?\s*bet|4b|4!|squeeze|sqz|re-?raise|reraise)\b/i.test(lower);

  const isPfr =
    isThreeBet ||
    /\b(open|opened|opens|opening|raise|raised|raises|raising|iso|iso'd|isod|isolated|isolating|rfi|jam|jammed|shove|shoved|all-?in|steal|stole|bet|bets|betting)\b/i.test(
      lower
    );

  // If user says "call", "limp", "flat", "defend" without raise keywords -> VPIP yes, PFR no
  const passiveOnly =
    /\b(limp|limped|limps|call|called|calls|flat|flatted|flats|defend|defended|complete|completed|overlimp)\b/i.test(
      lower
    ) && !isPfr;

  if (passiveOnly) {
    return { vpip: true, pfr: false, threeBet: false };
  }

  return { vpip: true, pfr: isPfr, threeBet: isThreeBet };
}

function parseStakesNumbers(stakes: string): { sb: number; bb: number } {
  const m = stakes.match(/\$?\s*(\d+(?:\.\d+)?)\s*\/\s*\$?\s*(\d+(?:\.\d+)?)/);
  if (m) {
    return { sb: parseFloat(m[1]) || 1, bb: parseFloat(m[2]) || 2 };
  }
  return { sb: 1, bb: 3 };
}

function formatDurationClock(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const hrs = Math.floor(s / 3600);
  const mins = Math.floor((s % 3600) / 60);
  const secs = s % 60;
  if (hrs > 0) {
    return `${hrs}h ${String(mins).padStart(2, '0')}m`;
  }
  return `${mins}m ${String(secs).padStart(2, '0')}s`;
}

function buildQuickLogHandRecord(
  pending: PendingHandItem,
  outcome: LiveHandOutcome,
  netUSD: number,
  session: Session,
  tableSize: TableSize
): HandRecord {
  const { sb, bb } = parseStakesNumbers(session.stakes);
  const effStack = Math.max(session.buyIn || 300, bb * 100);
  const order = TABLE_ORDERS[tableSize] || TABLE_ORDERS['8-max'];
  const heroPos: Position = order.includes(pending.position) ? pending.position : order[0];
  const heroIdx = order.indexOf(heroPos);
  const heroSeat = heroIdx + 1;

  const players: Player[] = order.map((pos, idx) => ({
    id: `seat_${idx + 1}`,
    name: pos === heroPos ? 'Hero' : pos,
    position: pos,
    seatNumber: idx + 1,
    chipStack: effStack,
    chipStackBB: Math.round((effStack / bb) * 10) / 10,
    isHero: pos === heroPos,
    cards: pos === heroPos ? pending.cards : undefined,
    avatarSeed: `live_${pos}`
  }));

  const won = outcome === 'won' || outcome === 'wonPreflop';
  const tags: string[] = ['Table Mate', 'Quick Log'];
  if (pending.threeBet) tags.push('3-Bet');
  else if (pending.pfr) tags.push('PFR');
  if (outcome === 'whiffed') tags.push('Whiffed');
  if (outcome === 'wonPreflop') tags.push('Won Preflop');

  const potType: PotType = pending.threeBet ? '3BP' : pending.pfr ? 'SRP' : 'LIMPED';
  const openAmt = pending.threeBet ? bb * 9 : pending.pfr ? bb * 4 : bb;
  const potAfterOpen = sb + bb + openAmt;

  const actions = [
    {
      id: `act_quick_${generateUUID().slice(0, 8)}`,
      street: 'preflop' as const,
      playerSeat: heroSeat,
      playerPosition: heroPos,
      playerName: 'Hero',
      actionType: (pending.pfr ? 'raise' : 'call') as 'raise' | 'call',
      amount: openAmt,
      amountBB: Math.round((openAmt / bb) * 10) / 10,
      potAfter: potAfterOpen,
      potAfterBB: Math.round((potAfterOpen / bb) * 10) / 10,
      isHero: true,
      description: `Hero ${pending.pfr ? `raises to $${openAmt}` : `calls $${openAmt}`} (${pending.rawText})`
    }
  ];

  const finalNet =
    netUSD !== 0
      ? netUSD
      : outcome === 'wonPreflop'
      ? Math.round(bb * 2.5)
      : outcome === 'whiffed'
      ? -openAmt
      : won
      ? openAmt * 2
      : -openAmt;

  return {
    id: `tm_${generateUUID()}`,
    sessionId: session.id,
    sessionName: session.name,
    date: new Date().toISOString(),
    stakes: session.stakes,
    smallBlind: sb,
    bigBlind: bb,
    room: session.room,
    tableSize,
    heroSeat,
    heroPosition: heroPos,
    heroCards: pending.cards,
    players,
    board: [],
    flop: null,
    turn: null,
    river: null,
    actions,
    potType,
    totalPot: Math.max(potAfterOpen, Math.abs(finalNet) * 2),
    totalPotBB: Math.round((Math.max(potAfterOpen, Math.abs(finalNet) * 2) / bb) * 10) / 10,
    effectiveStack: effStack,
    effectiveStackBB: Math.round((effStack / bb) * 10) / 10,
    netResult: finalNet,
    netResultBB: Math.round((finalNet / bb) * 10) / 10,
    won,
    winners: won
      ? [{ name: 'Hero', position: heroPos, amount: Math.max(potAfterOpen, Math.abs(finalNet)) }]
      : [],
    showdownCards: {},
    tags,
    notes: pending.rawText,
    analyzed: false,
    needsDetails: true,
    vpip: pending.vpip,
    pfr: pending.pfr,
    threeBet: pending.threeBet
  };
}

export const LiveSessionPWAView: React.FC<LiveSessionPWAViewProps> = ({
  defaultTableSize,
  authSession,
  onOpenAuthModal,
  onUpsertLiveSession,
  onLogLiveHand,
  onLogCheckIn,
  onOpenSessionInLibrary,
  onOpenDashboard
}) => {
  // Persisted UI preferences
  const [chatPrefs, setChatPrefs] = useState<{
    theme: 'stealth' | 'felt';
    fontScale: number;
    stealthCompact: boolean;
    lastVenue: string;
    lastStakes: string;
    lastBuyIn: string;
    lastInterval: number;
  }>(() => {
    try {
      const raw = localStorage.getItem(CHAT_PREFS_KEY);
      if (raw) return { ...JSON.parse(raw) };
    } catch {}
    return {
      theme: 'stealth',
      fontScale: 1.0,
      stealthCompact: false,
      lastVenue: 'Home Game',
      lastStakes: '$1/$3',
      lastBuyIn: '300',
      lastInterval: 0
    };
  });

  useEffect(() => {
    try {
      localStorage.setItem(CHAT_PREFS_KEY, JSON.stringify(chatPrefs));
    } catch {}
  }, [chatPrefs]);

  // Setup form state
  const [venue, setVenue] = useState(chatPrefs.lastVenue);
  const [stakes, setStakes] = useState(chatPrefs.lastStakes);
  const [buyInStr, setBuyInStr] = useState(chatPrefs.lastBuyIn);
  const [tableSize, setTableSize] = useState<TableSize>(defaultTableSize || '8-max');
  const [checkInInterval, setCheckInInterval] = useState<number>(chatPrefs.lastInterval);

  // Active live session persisted state
  const [liveState, setLiveState] = useState<PersistedLiveState | null>(() => {
    try {
      const raw = localStorage.getItem(ACTIVE_SESSION_STORAGE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw) as PersistedLiveState;
        if (parsed?.session?.id) return parsed;
      }
    } catch {}
    return null;
  });

  useEffect(() => {
    try {
      if (liveState) {
        localStorage.setItem(ACTIVE_SESSION_STORAGE_KEY, JSON.stringify(liveState));
      } else {
        localStorage.removeItem(ACTIVE_SESSION_STORAGE_KEY);
      }
    } catch {}
  }, [liveState]);

  // Live clock tick
  const [nowMs, setNowMs] = useState(Date.now());
  useEffect(() => {
    if (!liveState) return;
    const id = window.setInterval(() => setNowMs(Date.now()), 1000);
    return () => window.clearInterval(id);
  }, [Boolean(liveState)]);

  // Chat input, pending outcome queue, mic, add-on, end session modal
  const [draftText, setDraftText] = useState('');
  const [pendingQueue, setPendingQueue] = useState<PendingHandItem[]>([]);
  const [pendingBatchTotal, setPendingBatchTotal] = useState(0);
  const [outcomeNetInput, setOutcomeNetInput] = useState('');
  const [isRecording, setIsRecording] = useState(false);
  const [showAddOnModal, setShowAddOnModal] = useState(false);
  const [addOnAmountStr, setAddOnAmountStr] = useState('200');
  const [showEndModal, setShowEndModal] = useState(false);
  const [cashOutStr, setCashOutStr] = useState('');
  const [endedSummary, setEndedSummary] = useState<Session | null>(null);

  const chatEndRef = useRef<HTMLDivElement | null>(null);
  const recognitionRef = useRef<any>(null);
  const cashOutInputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    chatEndRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [liveState?.chatLog.length, pendingQueue.length, liveState?.dueCheckInNumber, liveState?.showBreakRestartPrompt]);

  // Elapsed active play seconds
  const elapsedSeconds = useMemo(() => {
    if (!liveState) return 0;
    const effectiveNow = liveState.status === 'paused' && liveState.pausedAtMs ? liveState.pausedAtMs : nowMs;
    return Math.max(0, Math.floor((effectiveNow - liveState.startedAtMs - liveState.totalPausedMs) / 1000));
  }, [liveState, nowMs]);

  // Check interval & break countdown timers
  useEffect(() => {
    if (!liveState) return;

    // 1. Check break timer expiry
    if (liveState.status === 'paused' && liveState.breakEndMs && nowMs >= liveState.breakEndMs && !liveState.showBreakRestartPrompt) {
      setLiveState(prev => (prev ? { ...prev, showBreakRestartPrompt: true } : prev));
    }

    // 2. Check mood interval due
    if (liveState.status === 'active' && liveState.checkInIntervalMinutes > 0 && liveState.dueCheckInNumber === null) {
      const intervalSec = liveState.checkInIntervalMinutes * 60;
      const completedIntervals = Math.floor(elapsedSeconds / intervalSec);
      if (completedIntervals > liveState.lastCheckInNumber) {
        setLiveState(prev =>
          prev
            ? {
                ...prev,
                dueCheckInNumber: prev.lastCheckInNumber + 1
              }
            : prev
        );
      }
    }
  }, [nowMs, elapsedSeconds, liveState]);

  const breakRemainingText = useMemo(() => {
    if (!liveState || liveState.status !== 'paused' || !liveState.breakEndMs) return null;
    const remSec = Math.ceil((liveState.breakEndMs - nowMs) / 1000);
    if (remSec <= 0) return "Break time's up";
    const mins = Math.ceil(remSec / 60);
    return `${mins}m left`;
  }, [liveState, nowMs]);

  // Start a new Live Session
  const handleStartSession = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleanVenue = venue.trim() || 'Live Poker';
    const cleanStakes = stakes.trim() || '$1/$3';
    const buyIn = Math.max(0, parseFloat(buyInStr) || 0);
    const nowIso = new Date().toISOString();
    const dateStr = nowIso.split('T')[0];
    const sessionUuid = generateUUID();
    const sessionId = `tm_session_${sessionUuid}`;

    const newSession: Session = {
      id: sessionId,
      name: `${cleanVenue} ${cleanStakes} (${dateStr})`,
      date: dateStr,
      room: cleanVenue,
      stakes: cleanStakes,
      handCount: 0,
      netResultBB: 0,
      netResultUSD: 0,
      source: 'tablemate',
      buyIn,
      cashOut: buyIn,
      createdAt: nowIso,
      endedAt: null,
      durationMinutes: 0,
      status: 'active',
      handsPerHour: 30,
      vpipHandsCount: 0,
      pfrHandsCount: 0,
      wonHandsCount: 0,
      lostHandsCount: 0,
      whiffedHandsCount: 0,
      wonPreflopCount: 0,
      checkIns: []
    };

    setChatPrefs(prev => ({
      ...prev,
      lastVenue: cleanVenue,
      lastStakes: cleanStakes,
      lastBuyIn: String(buyIn),
      lastInterval: checkInInterval
    }));

    const greeting =
      checkInInterval > 0
        ? `Session live at ${cleanVenue} (${cleanStakes}, $${buyIn} buy-in). Mood check-ins every ${checkInInterval}m. Type one or multiple hands (Enter for a new line) and hit Send.`
        : `Session live at ${cleanVenue} (${cleanStakes}, $${buyIn} buy-in). Check-ins set to None — chat stays quietly open whenever you want to log a hand.`;

    const initialState: PersistedLiveState = {
      session: newSession,
      tableSize,
      checkInIntervalMinutes: checkInInterval,
      status: 'active',
      startedAtMs: Date.now(),
      pausedAtMs: null,
      totalPausedMs: 0,
      breakEndMs: null,
      showBreakRestartPrompt: false,
      lastCheckInNumber: 0,
      dueCheckInNumber: null,
      chatLog: [
        {
          id: `msg_${generateUUID().slice(0, 8)}`,
          sender: 'bot',
          text: greeting,
          timestamp: nowIso
        }
      ],
      loggedHandIds: [],
      vpipCount: 0,
      pfrCount: 0,
      wonCount: 0,
      lostCount: 0,
      whiffedCount: 0,
      wonPreflopCount: 0
    };

    setEndedSummary(null);
    setLiveState(initialState);
    await onUpsertLiveSession(newSession);
  };

  // Toggle Pause / Resume manually
  const handleTogglePause = async () => {
    if (!liveState) return;
    const now = Date.now();
    if (liveState.status === 'active') {
      const updatedSession: Session = { ...liveState.session, status: 'paused' };
      setLiveState(prev =>
        prev
          ? {
              ...prev,
              status: 'paused',
              pausedAtMs: now,
              session: updatedSession,
              chatLog: [
                ...prev.chatLog,
                {
                  id: `msg_${generateUUID().slice(0, 8)}`,
                  sender: 'bot',
                  text: '⏸️ Session clock paused. Tap Resume whenever you sit back down.',
                  timestamp: new Date(now).toISOString()
                }
              ]
            }
          : prev
      );
      await onUpsertLiveSession(updatedSession);
    } else {
      const extraPaused = liveState.pausedAtMs ? Math.max(0, now - liveState.pausedAtMs) : 0;
      const updatedSession: Session = { ...liveState.session, status: 'active' };
      setLiveState(prev =>
        prev
          ? {
              ...prev,
              status: 'active',
              pausedAtMs: null,
              totalPausedMs: prev.totalPausedMs + extraPaused,
              breakEndMs: null,
              showBreakRestartPrompt: false,
              session: updatedSession,
              chatLog: [
                ...prev.chatLog,
                {
                  id: `msg_${generateUUID().slice(0, 8)}`,
                  sender: 'bot',
                  text: '▶️ Clock resumed! Welcome back.',
                  timestamp: new Date(now).toISOString()
                }
              ]
            }
          : prev
      );
      await onUpsertLiveSession(updatedSession);
    }
  };

  // Extend timed break
  const handleExtendBreak = (extraMins: number) => {
    const newEnd = Date.now() + extraMins * 60 * 1000;
    const endLabel = new Date(newEnd).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    setLiveState(prev =>
      prev
        ? {
            ...prev,
            breakEndMs: newEnd,
            showBreakRestartPrompt: false,
            chatLog: [
              ...prev.chatLog,
              {
                id: `msg_${generateUUID().slice(0, 8)}`,
                sender: 'user',
                text: `+${extraMins} min more`,
                timestamp: new Date().toISOString()
              },
              {
                id: `msg_${generateUUID().slice(0, 8)}`,
                sender: 'bot',
                text: `⏸️ Staying paused — I'll check back in ${extraMins}m (at ${endLabel}) before restarting the clock.`,
                timestamp: new Date().toISOString()
              }
            ]
          }
        : prev
    );
  };

  // Send chat message (supports multi-line hand batching, 0/none VPIP, and break keywords!)
  const handleSendMessage = async () => {
    if (!liveState) return;
    const raw = draftText.trim();
    if (!raw) return;
    setDraftText('');

    const nowIso = new Date().toISOString();

    // 1. Check break / pause intent first
    const breakIntent = parseBreakIntent(raw);
    if (breakIntent) {
      const now = Date.now();
      const targetEnd = breakIntent.durationMinutes ? now + breakIntent.durationMinutes * 60 * 1000 : null;
      const endLabel = targetEnd
        ? new Date(targetEnd).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
        : '';
      const reply = breakIntent.durationMinutes
        ? `⏸️ Clock paused for a ${breakIntent.durationMinutes}-min break (until ${endLabel}). I'll check in before restarting the clock.`
        : "⏸️ Clock paused for your break. I won't restart the clock until you confirm you're ready.";

      const updatedSession: Session = { ...liveState.session, status: 'paused' };
      setLiveState(prev =>
        prev
          ? {
              ...prev,
              status: 'paused',
              pausedAtMs: prev.status === 'active' ? now : prev.pausedAtMs,
              breakEndMs: targetEnd,
              showBreakRestartPrompt: false,
              session: updatedSession,
              chatLog: [
                ...prev.chatLog,
                { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'user', text: raw, timestamp: nowIso },
                { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'bot', text: reply, timestamp: nowIso }
              ]
            }
          : prev
      );
      await onUpsertLiveSession(updatedSession);
      return;
    }

    // 2. Check no-hands / 0 VPIP response
    if (isNoHandsResponse(raw)) {
      setLiveState(prev =>
        prev
          ? {
              ...prev,
              chatLog: [
                ...prev.chatLog,
                { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'user', text: raw, timestamp: nowIso },
                {
                  id: `msg_${generateUUID().slice(0, 8)}`,
                  sender: 'bot',
                  text: "Got it — 0 hands VPIP'd logged. Disciplined folding saves buy-ins!",
                  timestamp: nowIso
                }
              ]
            }
          : prev
      );
      return;
    }

    // 3. Split multi-line message into individual hands (Enter adds lines, Send submits batch)
    const lines = raw
      .split(/\n+/)
      .map(l => l.trim())
      .filter(l => l.length > 0 && !isNoHandsResponse(l));

    if (lines.length === 0) return;

    const newPending: PendingHandItem[] = lines.map(line => {
      const pos = extractPositionFromShorthand(line);
      const { cards, label } = extractCardsFromShorthand(line);
      const { vpip, pfr, threeBet } = detectPreflopStats(line);
      return {
        id: `pend_${generateUUID().slice(0, 8)}`,
        rawText: line,
        position: pos,
        cards,
        cardsLabel: label,
        vpip,
        pfr,
        threeBet
      };
    });

    setLiveState(prev =>
      prev
        ? {
            ...prev,
            chatLog: [
              ...prev.chatLog,
              { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'user', text: raw, timestamp: nowIso }
            ]
          }
        : prev
    );

    setPendingQueue(prev => [...prev, ...newPending]);
    setPendingBatchTotal(prev => (pendingQueue.length === 0 ? newPending.length : prev + newPending.length));
    setOutcomeNetInput('');
  };

  // Resolve top pending hand with chosen outcome
  const handleSelectOutcome = async (outcome: LiveHandOutcome) => {
    if (!liveState || pendingQueue.length === 0) return;
    const current = pendingQueue[0];
    const remaining = pendingQueue.slice(1);

    const parsedNet = outcomeNetInput.trim() !== '' ? parseFloat(outcomeNetInput.replace(/[^0-9.-]/g, '')) : 0;
    const signedNet =
      Number.isFinite(parsedNet) && parsedNet !== 0
        ? outcome === 'lost' || outcome === 'whiffed'
          ? -Math.abs(parsedNet)
          : Math.abs(parsedNet)
        : 0;

    const handRecord = buildQuickLogHandRecord(current, outcome, signedNet, liveState.session, liveState.tableSize);

    const nextVpip = liveState.vpipCount + (current.vpip ? 1 : 0);
    const nextPfr = liveState.pfrCount + (current.pfr ? 1 : 0);
    const nextWon = liveState.wonCount + (outcome === 'won' || outcome === 'wonPreflop' ? 1 : 0);
    const nextWonPreflop = liveState.wonPreflopCount + (outcome === 'wonPreflop' ? 1 : 0);
    const nextWhiffed = liveState.whiffedCount + (outcome === 'whiffed' ? 1 : 0);
    const nextLost = liveState.lostCount + (outcome === 'lost' ? 1 : 0);
    const nextHandCount = liveState.loggedHandIds.length + 1;

    const updatedSession: Session = {
      ...liveState.session,
      handCount: nextHandCount,
      durationMinutes: Math.max(1, Math.round(elapsedSeconds / 60)),
      vpipHandsCount: nextVpip,
      pfrHandsCount: nextPfr,
      wonHandsCount: nextWon,
      lostHandsCount: nextLost,
      whiffedHandsCount: nextWhiffed,
      wonPreflopCount: nextWonPreflop
    };

    const outcomeLabel =
      outcome === 'won'
        ? 'Won'
        : outcome === 'wonPreflop'
        ? 'Won Preflop'
        : outcome === 'whiffed'
        ? 'Whiffed ($0 postflop)'
        : 'Lost';

    const flags = [current.vpip ? 'VPIP' : null, current.pfr ? 'PFR' : null, current.threeBet ? '3-Bet' : null]
      .filter(Boolean)
      .join(' · ');

    const netTag =
      signedNet !== 0 ? ` (${signedNet > 0 ? `+$${signedNet}` : `-$${Math.abs(signedNet)}`})` : '';

    setPendingQueue(remaining);
    if (remaining.length === 0) setPendingBatchTotal(0);
    setOutcomeNetInput('');

    setLiveState(prev =>
      prev
        ? {
            ...prev,
            session: updatedSession,
            loggedHandIds: [...prev.loggedHandIds, handRecord.id],
            vpipCount: nextVpip,
            pfrCount: nextPfr,
            wonCount: nextWon,
            lostCount: nextLost,
            whiffedCount: nextWhiffed,
            wonPreflopCount: nextWonPreflop,
            chatLog: [
              ...prev.chatLog,
              {
                id: `msg_${generateUUID().slice(0, 8)}`,
                sender: 'bot',
                text: `Saved ${current.cardsLabel} (${current.position}) — ${outcomeLabel}${netTag}.`,
                badge: flags || undefined,
                timestamp: new Date().toISOString()
              }
            ]
          }
        : prev
    );

    await onLogLiveHand(handRecord, updatedSession, current.rawText);
  };

  // Answer Mood Check-In
  const handleSelectMood = async (mood: string) => {
    if (!liveState) return;
    const checkNum = liveState.dueCheckInNumber ?? liveState.lastCheckInNumber + 1;
    const nowIso = new Date().toISOString();
    const checkIn: TableMateCheckIn = {
      id: generateUUID(),
      sessionId: liveState.session.id,
      number: checkNum,
      mentalState: mood,
      answeredAt: nowIso,
      scheduledAt: nowIso
    };

    const nextCheckIns = [...(liveState.session.checkIns || []), checkIn];
    const updatedSession: Session = {
      ...liveState.session,
      checkIns: nextCheckIns
    };

    const isAlert = ALERT_MOODS.includes(mood);
    const botReply = isAlert
      ? `Check-in #${checkNum} logged: ${mood}. Consider a 5-min walk ("break for 5") to reset your A-game.`
      : `Check-in #${checkNum} logged: ${mood}. Locked in — keep playing solid!`;

    setLiveState(prev =>
      prev
        ? {
            ...prev,
            lastCheckInNumber: checkNum,
            dueCheckInNumber: null,
            session: updatedSession,
            chatLog: [
              ...prev.chatLog,
              { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'user', text: `Mood: ${mood}`, timestamp: nowIso },
              { id: `msg_${generateUUID().slice(0, 8)}`, sender: 'bot', text: botReply, timestamp: nowIso }
            ]
          }
        : prev
    );

    await onLogCheckIn(liveState.session.id, checkIn, updatedSession);
  };

  // Add-On / Rebuy
  const handleConfirmAddOn = async () => {
    if (!liveState) return;
    const amt = Math.max(0, parseFloat(addOnAmountStr) || 0);
    if (amt <= 0) return;

    const newBuyIn = (liveState.session.buyIn || 0) + amt;
    const updatedSession: Session = {
      ...liveState.session,
      buyIn: newBuyIn,
      cashOut: newBuyIn
    };

    setLiveState(prev =>
      prev
        ? {
            ...prev,
            session: updatedSession,
            chatLog: [
              ...prev.chatLog,
              {
                id: `msg_${generateUUID().slice(0, 8)}`,
                sender: 'bot',
                text: `💵 Added $${amt} rebuy/add-on. Total buy-in is now $${newBuyIn}.`,
                timestamp: new Date().toISOString()
              }
            ]
          }
        : prev
    );
    setShowAddOnModal(false);
    await onUpsertLiveSession(updatedSession);
  };

  // End Session
  const handleConfirmEndSession = async () => {
    if (!liveState) return;
    cashOutInputRef.current?.blur();
    const finalCashOut = Math.max(0, parseFloat(cashOutStr) || 0);
    const buyIn = liveState.session.buyIn || 0;
    const netUSD = Math.round((finalCashOut - buyIn) * 100) / 100;
    const { bb } = parseStakesNumbers(liveState.session.stakes);
    const netBB = Math.round((netUSD / bb) * 10) / 10;
    const durationMinutes = Math.max(1, Math.round(elapsedSeconds / 60));
    const endedAt = new Date().toISOString();

    const completedSession: Session = {
      ...liveState.session,
      cashOut: finalCashOut,
      netResultUSD: netUSD,
      netResultBB: netBB,
      durationMinutes,
      endedAt,
      status: 'ended'
    };

    await onUpsertLiveSession(completedSession);
    setEndedSummary(completedSession);
    setShowEndModal(false);
    setPendingQueue([]);
    setLiveState(null);
  };

  // Voice Dictation (Web Speech API)
  const toggleVoiceMic = () => {
    if (isRecording) {
      try {
        recognitionRef.current?.stop();
      } catch {}
      setIsRecording(false);
      return;
    }
    const SpeechRec = (window as any).SpeechRecognition || (window as any).webkitSpeechRecognition;
    if (!SpeechRec) {
      alert('Voice dictation is supported in Safari (iOS 15+) and Chrome.');
      return;
    }
    const rec = new SpeechRec();
    rec.lang = 'en-US';
    rec.interimResults = false;
    rec.continuous = false;
    rec.onresult = (event: any) => {
      const transcript = event.results?.[0]?.[0]?.transcript || '';
      if (transcript) {
        setDraftText(prev => (prev ? `${prev}\n${transcript}` : transcript));
      }
    };
    rec.onend = () => setIsRecording(false);
    rec.onerror = () => setIsRecording(false);
    recognitionRef.current = rec;
    setIsRecording(true);
    rec.start();
  };

  // Estimated VPIP / PFR % based on 30 hands/hr pace
  const estHandsDealt = Math.max(liveState?.loggedHandIds.length || 0, Math.round((elapsedSeconds / 3600) * 30));
  const vpipPct = estHandsDealt > 0 && liveState ? Math.min(100, Math.round((liveState.vpipCount / estHandsDealt) * 100)) : 0;
  const pfrPct = estHandsDealt > 0 && liveState ? Math.min(100, Math.round((liveState.pfrCount / estHandsDealt) * 100)) : 0;

  const fontSizePx = Math.round(14 * chatPrefs.fontScale);

  // ============================================================================
  // RENDER: COMPLETED SESSION SUMMARY CARD
  // ============================================================================
  if (!liveState && endedSummary) {
    const hrs = Math.max(0.05, (endedSummary.durationMinutes || 1) / 60);
    const hourly = Math.round((endedSummary.netResultUSD / hrs) * 100) / 100;
    const isWin = endedSummary.netResultUSD >= 0;

    return (
      <div className="flex-1 overflow-y-auto bg-[#0D0E11] p-4 sm:p-8 flex items-center justify-center">
        <div className="w-full max-w-md bg-[#13161F] border border-[#252A37] rounded-2xl p-6 space-y-5 shadow-2xl">
          <div className="text-center space-y-1">
            <div className="inline-flex items-center space-x-1.5 px-3 py-1 rounded-full bg-emerald-500/15 border border-emerald-500/35 text-[11px] font-bold text-emerald-300">
              <CheckCircle2 className="w-3.5 h-3.5" />
              <span>Session Saved to Table Mate</span>
            </div>
            <h2 className="text-lg font-extrabold text-white pt-1">{endedSummary.room}</h2>
            <p className="text-xs text-gray-400">
              {endedSummary.stakes} · {endedSummary.durationMinutes} min · {endedSummary.handCount} hands logged
            </p>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div className="bg-[#0E1016] border border-[#222631] rounded-xl p-3.5 text-center">
              <div className="text-[10px] uppercase tracking-wider text-gray-500 font-bold">Net Result</div>
              <div className={`text-xl font-extrabold font-mono mt-1 ${isWin ? 'text-emerald-400' : 'text-rose-400'}`}>
                {isWin ? `+$${endedSummary.netResultUSD}` : `-$${Math.abs(endedSummary.netResultUSD)}`}
              </div>
            </div>
            <div className="bg-[#0E1016] border border-[#222631] rounded-xl p-3.5 text-center">
              <div className="text-[10px] uppercase tracking-wider text-gray-500 font-bold">Hourly</div>
              <div className={`text-xl font-extrabold font-mono mt-1 ${hourly >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
                {hourly >= 0 ? `+$${hourly}/h` : `-$${Math.abs(hourly)}/h`}
              </div>
            </div>
          </div>

          <div className="text-xs text-gray-400 bg-[#0E1016] border border-[#222631] rounded-xl p-3 flex items-center justify-between">
            <span>Buy-In: <strong className="text-white">${endedSummary.buyIn}</strong></span>
            <span>Cash-Out: <strong className="text-white">${endedSummary.cashOut}</strong></span>
            <span>VPIP/PFR: <strong className="text-white">{endedSummary.vpipHandsCount || 0}/{endedSummary.pfrHandsCount || 0}</strong></span>
          </div>

          <div className="space-y-2.5">
            <button
              type="button"
              onClick={() => onOpenSessionInLibrary(endedSummary.id)}
              className="w-full flex items-center justify-center space-x-2 py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white shadow-lg transition"
            >
              <span>Review & Fill Hand Details in Library</span>
              <ArrowRight className="w-4 h-4" />
            </button>
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={onOpenDashboard}
                className="py-2 rounded-xl bg-[#1C202D] hover:bg-[#252B3B] border border-[#2B3245] text-xs font-bold text-gray-200 transition"
              >
                Dashboard
              </button>
              <button
                type="button"
                onClick={() => setEndedSummary(null)}
                className="py-2 rounded-xl bg-[#1C202D] hover:bg-[#252B3B] border border-[#2B3245] text-xs font-bold text-gray-200 transition"
              >
                New Session
              </button>
            </div>
          </div>
        </div>
      </div>
    );
  }

  // ============================================================================
  // RENDER: START NEW LIVE SESSION SCREEN
  // ============================================================================
  if (!liveState) {
    return (
      <div className="flex-1 overflow-y-auto bg-[#0D0E11] px-4 py-5 sm:p-8">
        <div className="max-w-lg mx-auto space-y-5 pb-6">
          {/* Header */}
          <div className="flex items-start justify-between gap-3">
            <div>
              <div className="inline-flex items-center space-x-1.5 text-[11px] font-bold uppercase tracking-wider text-emerald-400">
                <Radio className="w-3.5 h-3.5" />
                <span>Live Mobile Logger · PWA</span>
              </div>
              <h1 className="text-xl font-extrabold text-white mt-0.5">Start Live Poker Session</h1>
              <p className="text-xs text-gray-400 mt-1">
                Hands save straight into your Table Mate Hand Library & Replayer.
              </p>
            </div>

            <button
              type="button"
              onClick={onOpenAuthModal}
              className={`shrink-0 flex items-center space-x-1.5 px-3 py-1.5 rounded-xl border text-[11px] font-bold transition ${
                authSession
                  ? 'bg-emerald-500/10 border-emerald-500/35 text-emerald-300 hover:bg-emerald-500/20'
                  : 'bg-[#171B26] border-[#293042] text-gray-300 hover:text-white'
              }`}
            >
              {authSession ? <Cloud className="w-3.5 h-3.5" /> : <CloudOff className="w-3.5 h-3.5 text-gray-500" />}
              <span>{authSession ? 'Cloud Sync On' : 'Local Only'}</span>
            </button>
          </div>

          {!authSession && (
            <div className="bg-[#141824] border border-[#252C3E] rounded-xl p-3.5 flex items-center justify-between gap-3">
              <div className="flex items-start space-x-2.5">
                <ShieldCheck className="w-4 h-4 text-emerald-400 shrink-0 mt-0.5" />
                <div className="text-[11px] text-gray-300 leading-relaxed">
                  <strong className="text-white">Private Local Mode:</strong> Your sessions stay on this device only. Sign in to sync across your phone & laptop.
                </div>
              </div>
              <button
                type="button"
                onClick={onOpenAuthModal}
                className="shrink-0 px-3 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-500 text-[11px] font-bold text-white transition"
              >
                Sign In
              </button>
            </div>
          )}

          {/* Start Form */}
          <form onSubmit={handleStartSession} className="bg-[#13161F] border border-[#232836] rounded-2xl p-5 space-y-4 shadow-xl">
            {/* Venue */}
            <div className="space-y-1.5">
              <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                Venue / Room
              </label>
              <input
                type="text"
                value={venue}
                onChange={e => setVenue(e.target.value)}
                placeholder="e.g., Bellagio, Home Game, Wynn"
                className="w-full bg-[#0D0F15] border border-[#282F40] rounded-xl px-3.5 py-2.5 text-sm text-white placeholder-gray-600 focus:outline-none focus:border-emerald-500"
              />
              <div className="flex flex-wrap gap-1.5 pt-0.5">
                {['Home Game', 'Bellagio', 'Wynn', 'Aria', 'Local Casino'].map(v => (
                  <button
                    key={v}
                    type="button"
                    onClick={() => setVenue(v)}
                    className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border transition ${
                      venue === v
                        ? 'bg-emerald-500/15 border-emerald-500/40 text-emerald-300'
                        : 'bg-[#191D29] border-[#262C3D] text-gray-400 hover:text-white'
                    }`}
                  >
                    {v}
                  </button>
                ))}
              </div>
            </div>

            {/* Stakes & Buy-In */}
            <div className="grid grid-cols-2 gap-3">
              <div className="space-y-1.5">
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                  Stakes
                </label>
                <input
                  type="text"
                  value={stakes}
                  onChange={e => setStakes(e.target.value)}
                  placeholder="$1/$3"
                  className="w-full bg-[#0D0F15] border border-[#282F40] rounded-xl px-3.5 py-2.5 text-sm font-mono text-white focus:outline-none focus:border-emerald-500"
                />
                <div className="flex flex-wrap gap-1">
                  {['$1/$2', '$1/$3', '$2/$5', '$5/$10'].map(st => (
                    <button
                      key={st}
                      type="button"
                      onClick={() => setStakes(st)}
                      className={`px-2 py-0.5 rounded text-[10px] font-mono font-bold border transition ${
                        stakes === st
                          ? 'bg-primary/20 border-primary/50 text-primary'
                          : 'bg-[#191D29] border-[#262C3D] text-gray-400 hover:text-white'
                      }`}
                    >
                      {st}
                    </button>
                  ))}
                </div>
              </div>

              <div className="space-y-1.5">
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                  Buy-In ($)
                </label>
                <input
                  type="number"
                  inputMode="decimal"
                  min={0}
                  value={buyInStr}
                  onChange={e => setBuyInStr(e.target.value)}
                  className="w-full bg-[#0D0F15] border border-[#282F40] rounded-xl px-3.5 py-2.5 text-sm font-mono text-white focus:outline-none focus:border-emerald-500"
                />
                <div className="flex flex-wrap gap-1">
                  {['200', '300', '500', '1000'].map(amt => (
                    <button
                      key={amt}
                      type="button"
                      onClick={() => setBuyInStr(amt)}
                      className={`px-2 py-0.5 rounded text-[10px] font-mono font-bold border transition ${
                        buyInStr === amt
                          ? 'bg-emerald-500/20 border-emerald-500/50 text-emerald-300'
                          : 'bg-[#191D29] border-[#262C3D] text-gray-400 hover:text-white'
                      }`}
                    >
                      ${amt}
                    </button>
                  ))}
                </div>
              </div>
            </div>

            {/* Table Size */}
            <div className="space-y-1.5">
              <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                Table Size
              </label>
              <div className="grid grid-cols-4 gap-1.5">
                {(['6-max', '7-max', '8-max', '9-max'] as TableSize[]).map(sz => (
                  <button
                    key={sz}
                    type="button"
                    onClick={() => setTableSize(sz)}
                    className={`py-2 rounded-xl text-xs font-bold border transition ${
                      tableSize === sz
                        ? 'bg-primary/20 border-primary/50 text-primary'
                        : 'bg-[#191D29] border-[#262C3D] text-gray-400 hover:text-white'
                    }`}
                  >
                    {sz}
                  </button>
                ))}
              </div>
            </div>

            {/* Check-In Interval */}
            <div className="space-y-1.5">
              <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                Mood Check-In Interval
              </label>
              <div className="grid grid-cols-5 gap-1.5">
                {[
                  { label: 'None', mins: 0 },
                  { label: '15m', mins: 15 },
                  { label: '30m', mins: 30 },
                  { label: '45m', mins: 45 },
                  { label: '60m', mins: 60 }
                ].map(opt => (
                  <button
                    key={opt.mins}
                    type="button"
                    onClick={() => setCheckInInterval(opt.mins)}
                    className={`py-2 rounded-xl text-xs font-bold border transition ${
                      checkInInterval === opt.mins
                        ? 'bg-emerald-500/20 border-emerald-500/50 text-emerald-300'
                        : 'bg-[#191D29] border-[#262C3D] text-gray-400 hover:text-white'
                    }`}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
              <p className="text-[11px] text-gray-500">
                {checkInInterval === 0
                  ? 'Silent mode — stays open waiting for your hand notes whenever you want.'
                  : `Prompts a quick mood check-in every ${checkInInterval} minutes while open.`}
              </p>
            </div>

            {/* Theme Selection */}
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setChatPrefs(p => ({ ...p, theme: 'stealth' }))}
                className={`p-2.5 rounded-xl border text-left transition ${
                  chatPrefs.theme === 'stealth'
                    ? 'bg-blue-500/15 border-blue-500/45 text-white'
                    : 'bg-[#191D29] border-[#262C3D] text-gray-400'
                }`}
              >
                <div className="text-xs font-bold">Stealth Chat</div>
                <div className="text-[10px] text-gray-400 mt-0.5">Looks like a text thread at the table</div>
              </button>
              <button
                type="button"
                onClick={() => setChatPrefs(p => ({ ...p, theme: 'felt' }))}
                className={`p-2.5 rounded-xl border text-left transition ${
                  chatPrefs.theme === 'felt'
                    ? 'bg-emerald-500/15 border-emerald-500/45 text-white'
                    : 'bg-[#191D29] border-[#262C3D] text-gray-400'
                }`}
              >
                <div className="text-xs font-bold">Poker Felt</div>
                <div className="text-[10px] text-gray-400 mt-0.5">Live VPIP/PFR dashboard + chat</div>
              </button>
            </div>

            <button
              type="submit"
              className="w-full flex items-center justify-center space-x-2 py-3 rounded-xl bg-gradient-to-r from-emerald-600 to-emerald-500 hover:from-emerald-500 hover:to-emerald-400 text-sm font-extrabold text-white shadow-lg shadow-emerald-950/50 transition"
            >
              <Play className="w-4 h-4 fill-white" />
              <span>Start Live Session</span>
            </button>
          </form>

          {/* Add to Home Screen Tip */}
          <div className="bg-[#12151E] border border-[#222631] rounded-xl p-3.5 text-[11px] text-gray-400 space-y-1">
            <div className="font-bold text-gray-200 flex items-center space-x-1.5">
              <Sparkles className="w-3.5 h-3.5 text-amber-400" />
              <span>Tip: Install on iPhone / Android Home Screen</span>
            </div>
            <p className="leading-relaxed">
              In Safari on iPhone, tap the <strong className="text-gray-200">Share</strong> icon → <strong className="text-gray-200">Add to Home Screen</strong>. It launches full-screen like a native app and never expires.
            </p>
          </div>
        </div>
      </div>
    );
  }

  // ============================================================================
  // RENDER: ACTIVE LIVE SESSION (STEALTH CHAT / POKER FELT)
  // ============================================================================
  const currentPending = pendingQueue[0] || null;
  const pendingStepIdx = pendingBatchTotal > 0 ? pendingBatchTotal - pendingQueue.length + 1 : 1;

  return (
    <div
      className={`flex-1 flex flex-col h-full overflow-hidden ${
        chatPrefs.theme === 'stealth' ? 'bg-[#000000]' : 'bg-[#0B1410]'
      }`}
    >
      {/* Top Bar */}
      <div
        className={`shrink-0 px-3 sm:px-5 py-2.5 border-b flex items-center justify-between gap-2 ${
          chatPrefs.theme === 'stealth'
            ? 'bg-[#121215] border-[#24242A]'
            : 'bg-[#0D1E16] border-emerald-900/60'
        }`}
      >
        <div className="min-w-0 flex items-center space-x-2.5">
          <div
            className={`w-2.5 h-2.5 rounded-full shrink-0 ${
              liveState.status === 'active'
                ? 'bg-emerald-400 animate-pulse'
                : 'bg-amber-400'
            }`}
          />
          <div className="min-w-0">
            <div className="text-xs sm:text-sm font-extrabold text-white truncate">
              {chatPrefs.stealthCompact ? 'Messages' : `${liveState.session.room} · ${liveState.session.stakes}`}
            </div>
            <div className="flex items-center space-x-2 text-[11px] font-mono text-gray-400">
              <span className="flex items-center space-x-1">
                <Clock className="w-3 h-3" />
                <span>{formatDurationClock(elapsedSeconds)}</span>
              </span>
              {liveState.status === 'paused' && (
                <span className="text-amber-400 font-bold">
                  PAUSED {breakRemainingText ? `· ${breakRemainingText}` : ''}
                </span>
              )}
            </div>
          </div>
        </div>

        {/* Action Controls */}
        <div className="flex items-center space-x-1.5 shrink-0">
          <button
            type="button"
            onClick={() => setChatPrefs(p => ({ ...p, stealthCompact: !p.stealthCompact }))}
            title={chatPrefs.stealthCompact ? 'Show live poker stats' : 'Hide poker stats (Stealth)'}
            className="p-2 rounded-lg bg-[#1C1E26] hover:bg-[#272A35] text-gray-300 transition"
          >
            {chatPrefs.stealthCompact ? <Eye className="w-3.5 h-3.5" /> : <EyeOff className="w-3.5 h-3.5" />}
          </button>

          <button
            type="button"
            onClick={() =>
              setChatPrefs(p => ({
                ...p,
                fontScale: p.fontScale >= 1.45 ? 1.0 : Math.round((p.fontScale + 0.15) * 100) / 100
              }))
            }
            title="Cycle chat text size"
            className="p-2 rounded-lg bg-[#1C1E26] hover:bg-[#272A35] text-gray-300 transition"
          >
            <Type className="w-3.5 h-3.5" />
          </button>

          <button
            type="button"
            onClick={handleTogglePause}
            title={liveState.status === 'active' ? 'Pause session clock' : 'Resume session clock'}
            className={`p-2 rounded-lg transition ${
              liveState.status === 'paused'
                ? 'bg-amber-500/20 text-amber-300 border border-amber-500/40'
                : 'bg-[#1C1E26] hover:bg-[#272A35] text-gray-300'
            }`}
          >
            {liveState.status === 'active' ? <Pause className="w-3.5 h-3.5" /> : <Play className="w-3.5 h-3.5" />}
          </button>

          <button
            type="button"
            onClick={() => {
              setLiveState(prev =>
                prev ? { ...prev, dueCheckInNumber: prev.lastCheckInNumber + 1 } : prev
              );
            }}
            title="Log Mood Check-In"
            className="p-2 rounded-lg bg-[#1C1E26] hover:bg-[#272A35] text-gray-300 transition"
          >
            <Smile className="w-3.5 h-3.5" />
          </button>

          <button
            type="button"
            onClick={() => setShowAddOnModal(true)}
            title="Add Rebuy / Add-On"
            className="px-2 py-1.5 rounded-lg bg-[#1C1E26] hover:bg-[#272A35] text-[11px] font-bold text-emerald-300 transition"
          >
            +$
          </button>

          <button
            type="button"
            onClick={() => {
              setCashOutStr(String(liveState.session.buyIn || 0));
              setShowEndModal(true);
            }}
            className="flex items-center space-x-1 px-2.5 py-1.5 rounded-lg bg-rose-600/20 hover:bg-rose-600/35 border border-rose-500/40 text-[11px] font-bold text-rose-300 transition"
          >
            <Square className="w-3 h-3 fill-current" />
            <span>End</span>
          </button>
        </div>
      </div>

      {/* Collapsible Live Stats Strip */}
      {!chatPrefs.stealthCompact && (
        <div
          className={`shrink-0 px-3 sm:px-5 py-2 border-b grid grid-cols-4 gap-2 text-center ${
            chatPrefs.theme === 'stealth'
              ? 'bg-[#0B0C0F] border-[#1E2028]'
              : 'bg-[#0A1812] border-emerald-900/40'
          }`}
        >
          <div>
            <div className="text-[10px] uppercase text-gray-500 font-bold">Buy-In</div>
            <div className="text-xs font-mono font-extrabold text-white">${liveState.session.buyIn || 0}</div>
          </div>
          <div>
            <div className="text-[10px] uppercase text-gray-500 font-bold">Hands</div>
            <div className="text-xs font-mono font-extrabold text-emerald-400">{liveState.loggedHandIds.length}</div>
          </div>
          <div>
            <div className="text-[10px] uppercase text-gray-500 font-bold">VPIP</div>
            <div className="text-xs font-mono font-extrabold text-blue-400">
              {vpipPct}% <span className="text-[10px] text-gray-500">({liveState.vpipCount})</span>
            </div>
          </div>
          <div>
            <div className="text-[10px] uppercase text-gray-500 font-bold">PFR</div>
            <div className="text-xs font-mono font-extrabold text-amber-400">
              {pfrPct}% <span className="text-[10px] text-gray-500">({liveState.pfrCount})</span>
            </div>
          </div>
        </div>
      )}

      {/* Chat Stream */}
      <div className="flex-1 overflow-y-auto px-3 sm:px-5 py-4 space-y-3">
        {liveState.chatLog.map(entry => {
          const isUser = entry.sender === 'user';
          return (
            <div key={entry.id} className={`flex ${isUser ? 'justify-end' : 'justify-start'}`}>
              <div
                style={{ fontSize: `${fontSizePx}px`, lineHeight: 1.4 }}
                className={`max-w-[85%] sm:max-w-[70%] rounded-2xl px-3.5 py-2.5 whitespace-pre-wrap break-words ${
                  isUser
                    ? chatPrefs.theme === 'stealth'
                      ? 'bg-[#0A84FF] text-white rounded-br-md'
                      : 'bg-emerald-600 text-white rounded-br-md'
                    : chatPrefs.theme === 'stealth'
                    ? 'bg-[#262629] text-gray-100 rounded-bl-md'
                    : 'bg-[#152820] border border-emerald-900/60 text-gray-100 rounded-bl-md'
                }`}
              >
                <div>{entry.text}</div>
                {entry.badge && (
                  <div className="mt-1.5 inline-block px-2 py-0.5 rounded-full bg-black/25 text-[10px] font-mono font-bold text-emerald-300">
                    {entry.badge}
                  </div>
                )}
              </div>
            </div>
          );
        })}

        {/* Break Restart Check-In Card */}
        {liveState.status === 'paused' && liveState.showBreakRestartPrompt && (
          <div className="bg-amber-950/35 border border-amber-500/45 rounded-2xl p-4 space-y-3 max-w-md">
            <div className="flex items-center space-x-2 text-amber-300 font-bold text-xs">
              <Coffee className="w-4 h-4" />
              <span>Break timer finished — ready to restart the clock?</span>
            </div>
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                onClick={handleTogglePause}
                className="px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white transition"
              >
                Restart Clock
              </button>
              <button
                type="button"
                onClick={() => handleExtendBreak(5)}
                className="px-3 py-2 rounded-xl bg-[#202430] hover:bg-[#2A3040] text-xs font-bold text-gray-200 transition"
              >
                +5 min
              </button>
              <button
                type="button"
                onClick={() => handleExtendBreak(10)}
                className="px-3 py-2 rounded-xl bg-[#202430] hover:bg-[#2A3040] text-xs font-bold text-gray-200 transition"
              >
                +10 min
              </button>
            </div>
          </div>
        )}

        {/* Mood Check-In Card */}
        {liveState.dueCheckInNumber !== null && (
          <div className="bg-[#161A26] border border-blue-500/40 rounded-2xl p-4 space-y-3 max-w-md">
            <div className="flex items-center justify-between">
              <div className="flex items-center space-x-2 text-blue-300 text-xs font-extrabold">
                <Smile className="w-4 h-4" />
                <span>Mood Check-In #{liveState.dueCheckInNumber} — How are you feeling?</span>
              </div>
              <button
                type="button"
                onClick={() => setLiveState(prev => (prev ? { ...prev, dueCheckInNumber: null } : prev))}
                className="text-gray-500 hover:text-white"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            <div className="grid grid-cols-2 gap-2">
              {POSITIVE_MOODS.map(m => (
                <button
                  key={m}
                  type="button"
                  onClick={() => handleSelectMood(m)}
                  className="px-3 py-2 rounded-xl bg-emerald-500/15 hover:bg-emerald-500/25 border border-emerald-500/35 text-xs font-bold text-emerald-200 text-left transition"
                >
                  {m}
                </button>
              ))}
              {ALERT_MOODS.map(m => (
                <button
                  key={m}
                  type="button"
                  onClick={() => handleSelectMood(m)}
                  className="px-3 py-2 rounded-xl bg-amber-500/15 hover:bg-amber-500/25 border border-amber-500/35 text-xs font-bold text-amber-200 text-left transition"
                >
                  {m}
                </button>
              ))}
            </div>
          </div>
        )}

        {/* Pending Hand Outcome Picker */}
        {currentPending && (
          <div className="bg-[#161A26] border border-emerald-500/45 rounded-2xl p-4 space-y-3 max-w-md shadow-lg">
            <div className="flex items-center justify-between gap-2">
              <div className="text-xs font-extrabold text-emerald-300">
                Outcome {pendingBatchTotal > 1 ? `(${pendingStepIdx} of ${pendingBatchTotal})` : ''}
              </div>
              <span className="text-[11px] font-mono text-gray-400">
                {currentPending.cardsLabel} · {currentPending.position}
                {currentPending.pfr ? ' · PFR' : ' · VPIP'}
              </span>
            </div>

            <div className="text-xs text-white bg-[#0D1017] border border-[#242B3D] rounded-xl px-3 py-2 font-mono">
              {currentPending.rawText}
            </div>

            <div className="flex items-center space-x-2">
              <input
                type="number"
                inputMode="decimal"
                value={outcomeNetInput}
                onChange={e => setOutcomeNetInput(e.target.value)}
                placeholder="Optional net $ (e.g. 45)"
                className="flex-1 bg-[#0D1017] border border-[#283044] rounded-xl px-3 py-2 text-xs font-mono text-white placeholder-gray-500 focus:outline-none focus:border-emerald-500"
              />
            </div>

            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => handleSelectOutcome('won')}
                className="py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white transition"
              >
                Won
              </button>
              <button
                type="button"
                onClick={() => handleSelectOutcome('wonPreflop')}
                className="py-2.5 rounded-xl bg-emerald-500/20 hover:bg-emerald-500/30 border border-emerald-500/45 text-xs font-bold text-emerald-300 transition"
              >
                Won Preflop
              </button>
              <button
                type="button"
                onClick={() => handleSelectOutcome('whiffed')}
                className="py-2.5 rounded-xl bg-amber-500/20 hover:bg-amber-500/30 border border-amber-500/45 text-xs font-bold text-amber-300 transition"
              >
                Whiffed ($0 postflop)
              </button>
              <button
                type="button"
                onClick={() => handleSelectOutcome('lost')}
                className="py-2.5 rounded-xl bg-rose-600/80 hover:bg-rose-500 text-xs font-extrabold text-white transition"
              >
                Lost
              </button>
            </div>
          </div>
        )}

        <div ref={chatEndRef} />
      </div>

      {/* Bottom Chat Composer (Multi-line Enter + explicit Send button + Voice Mic) */}
      <div
        className={`shrink-0 px-3 sm:px-5 py-2.5 border-t ${
          chatPrefs.theme === 'stealth'
            ? 'bg-[#121215] border-[#24242A]'
            : 'bg-[#0D1E16] border-emerald-900/60'
        }`}
      >
        <div className="flex items-end space-x-2 max-w-3xl mx-auto">
          <button
            type="button"
            onClick={toggleVoiceMic}
            title="Dictate hand with voice"
            className={`p-2.5 rounded-full shrink-0 transition ${
              isRecording
                ? 'bg-rose-500 text-white animate-pulse'
                : 'bg-[#22242C] hover:bg-[#2E313D] text-gray-300'
            }`}
          >
            {isRecording ? <MicOff className="w-4 h-4" /> : <Mic className="w-4 h-4" />}
          </button>

          <textarea
            rows={Math.min(4, Math.max(1, draftText.split('\n').length))}
            value={draftText}
            onChange={e => setDraftText(e.target.value)}
            placeholder='e.g. "open KK UTG" (Enter for more hands, Send when ready)'
            style={{ fontSize: `${Math.max(14, fontSizePx)}px` }}
            className="flex-1 bg-[#1C1D22] border border-[#2F323E] rounded-2xl px-3.5 py-2 text-white placeholder-gray-500 focus:outline-none focus:border-blue-500 resize-none max-h-32"
          />

          <button
            type="button"
            disabled={!draftText.trim()}
            onClick={handleSendMessage}
            className="p-2.5 rounded-full bg-[#0A84FF] hover:bg-blue-500 disabled:opacity-35 text-white shrink-0 transition shadow"
          >
            <Send className="w-4 h-4" />
          </button>
        </div>
      </div>

      {/* Add-On / Rebuy Modal */}
      {showAddOnModal && (
        <div className="fixed inset-0 z-50 bg-black/75 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="w-full max-w-xs bg-[#141721] border border-[#282F40] rounded-2xl p-5 space-y-4 shadow-2xl">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-extrabold text-white">Add Rebuy / Add-On</h3>
              <button type="button" onClick={() => setShowAddOnModal(false)} className="text-gray-400 hover:text-white">
                <X className="w-4 h-4" />
              </button>
            </div>
            <input
              type="number"
              inputMode="decimal"
              value={addOnAmountStr}
              onChange={e => setAddOnAmountStr(e.target.value)}
              className="w-full bg-[#0D0F15] border border-[#2B3347] rounded-xl px-3.5 py-2.5 text-base font-mono text-white focus:outline-none focus:border-emerald-500"
            />
            <div className="grid grid-cols-3 gap-1.5">
              {['100', '200', '300'].map(amt => (
                <button
                  key={amt}
                  type="button"
                  onClick={() => setAddOnAmountStr(amt)}
                  className="py-1.5 rounded-lg bg-[#1D2230] text-xs font-mono font-bold text-gray-200 hover:text-white"
                >
                  +${amt}
                </button>
              ))}
            </div>
            <button
              type="button"
              onClick={handleConfirmAddOn}
              className="w-full py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white transition"
            >
              Add to Buy-In
            </button>
          </div>
        </div>
      )}

      {/* End Session Modal */}
      {showEndModal && (
        <div className="fixed inset-0 z-50 bg-black/75 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="w-full max-w-sm bg-[#141721] border border-[#282F40] rounded-2xl p-5 space-y-4 shadow-2xl">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-extrabold text-white">End Live Session</h3>
              <button type="button" onClick={() => setShowEndModal(false)} className="text-gray-400 hover:text-white">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="space-y-1.5">
              <div className="flex items-center justify-between">
                <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400">
                  Final Cash-Out ($)
                </label>
                <button
                  type="button"
                  onClick={() => cashOutInputRef.current?.blur()}
                  className="text-[11px] font-bold text-blue-400 hover:text-blue-300"
                >
                  Done
                </button>
              </div>
              <input
                ref={cashOutInputRef}
                type="number"
                inputMode="decimal"
                value={cashOutStr}
                onChange={e => setCashOutStr(e.target.value)}
                onKeyDown={e => {
                  if (e.key === 'Enter') cashOutInputRef.current?.blur();
                }}
                className="w-full bg-[#0D0F15] border border-[#2B3347] rounded-xl px-3.5 py-3 text-lg font-mono font-bold text-white focus:outline-none focus:border-emerald-500"
              />
            </div>

            {(() => {
              const buyIn = liveState.session.buyIn || 0;
              const co = Math.max(0, parseFloat(cashOutStr) || 0);
              const net = Math.round((co - buyIn) * 100) / 100;
              return (
                <div className="bg-[#0E1016] border border-[#222631] rounded-xl p-3 flex items-center justify-between text-xs">
                  <span className="text-gray-400">Buy-In: <strong className="text-white">${buyIn}</strong></span>
                  <span className={`font-mono font-extrabold ${net >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
                    Net: {net >= 0 ? `+$${net}` : `-$${Math.abs(net)}`}
                  </span>
                </div>
              );
            })()}

            <div className="flex items-center space-x-2">
              <button
                type="button"
                onClick={() => setShowEndModal(false)}
                className="flex-1 py-2.5 rounded-xl bg-[#1F2433] text-xs font-bold text-gray-300"
              >
                Keep Playing
              </button>
              <button
                type="button"
                onClick={handleConfirmEndSession}
                className="flex-1 py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white shadow-lg"
              >
                Complete Session
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
