import {
  Card,
  Rank,
  Suit,
  HandRecord,
  HandAction,
  Player,
  Position,
  PotType,
  Session,
  TableMateCheckIn
} from '../types/poker';
import { parseSingleHand } from './handHistoryParser';
import { normalizeCardEmojis, parseCard } from './handParser';

export const DEFAULT_SUPABASE_URL = 'https://uhoadimuercsktbblvxe.supabase.co';
export const DEFAULT_SUPABASE_ANON_KEY = 'sb_publishable_2ZE3rb5jXLMjE-XSh9Uu8g_ys6fMvX1';

export interface SupabaseHandRow {
  id: string;
  session_id: string;
  check_in_id?: string | null;
  tag?: string | null;
  hero_position?: string | null;
  villain_position?: string | null;
  hero_cards?: string | null;
  headline?: string | null;
  pot_size?: number | null;
  profit_loss?: number | null;
  effective_stacks?: string | null;
  villains_detail?: string | null;
  preflop_action?: string | null;
  flop_action?: string | null;
  turn_action?: string | null;
  river_action?: string | null;
  hand_result?: string | null;
  hand_notes?: string | null;
  outcome?: string | null;
  vpip?: boolean | null;
  pfr?: boolean | null;
  created_at?: string | null;
}

export interface SupabaseCheckInRow {
  id: string;
  session_id: string;
  number?: number | null;
  mental_state?: string | null;
  answered_at?: string | null;
  scheduled_at?: string | null;
}

export interface SupabaseSessionRow {
  id: string;
  venue?: string | null;
  game?: string | null;
  buy_in?: number | null;
  cash_out?: number | null;
  planned_length_minutes?: number | null;
  check_in_interval_minutes?: number | null;
  status?: string | null;
  created_at?: string | null;
  ended_at?: string | null;
  hands_per_hour?: number | null;
  manual_hands_dealt?: number | null;
  hands?: SupabaseHandRow[];
  check_ins?: SupabaseCheckInRow[];
}

export interface TableMateSyncSummary {
  sessions: Session[];
  hands: HandRecord[];
  sessionsCount: number;
  handsCount: number;
  checkInsCount: number;
  syncedAt: string;
}

const VALID_RANKS: Rank[] = ['A', 'K', 'Q', 'J', 'T', '9', '8', '7', '6', '5', '4', '3', '2'];
const EIGHT_MAX_ORDER: Position[] = ['BTN', 'SB', 'BB', 'UTG', 'UTG+1', 'LJ', 'HJ', 'CO'];

const NO_VPIP_REGEX =
  /^\s*(0|none|nothing|nada|zero|zip|n\/a|na|no\s+hands?|folded?\s+all|did\s+not\s+vpip|didn['’]?t\s+vpip|no\s+vpip)\b/i;

export function isNoVpipRow(row: SupabaseHandRow): boolean {
  const tag = (row.tag || '').trim();
  const headline = (row.headline || '').trim();
  if (NO_VPIP_REGEX.test(tag) || NO_VPIP_REGEX.test(headline)) return true;
  if (/did\s+not\s+vpip/i.test(tag) || /did\s+not\s+vpip/i.test(headline)) return true;
  if (row.vpip === false && !row.hero_cards && !row.preflop_action && !tag) return true;
  return false;
}

function parseStakes(gameStr?: string | null): { smallBlind: number; bigBlind: number; stakesLabel: string } {
  const text = (gameStr || '$1/$3 NLH').trim();
  const match = text.match(/\$?\s*(\d+(?:\.\d+)?)\s*\/\s*\$?\s*(\d+(?:\.\d+)?)/);
  if (match) {
    const sb = parseFloat(match[1]) || 1;
    const bb = parseFloat(match[2]) || 2;
    return {
      smallBlind: sb,
      bigBlind: bb,
      stakesLabel: `$${sb}/$${bb}`
    };
  }
  return { smallBlind: 1, bigBlind: 3, stakesLabel: '$1/$3' };
}

function parseEffectiveStackUSD(raw?: string | null, buyIn?: number | null, bb = 3): number {
  if (raw) {
    const cleaned = raw.replace(/,/g, '');
    const m = cleaned.match(/\$?\s*(\d+(?:\.\d+)?)/);
    if (m) {
      const val = parseFloat(m[1]);
      if (val > 0) return val;
    }
  }
  if (buyIn && buyIn > 0) return buyIn;
  return Math.max(200, bb * 100);
}

function normalizePosition(raw?: string | null, fallbackText = ''): Position {
  const combined = `${raw || ''} ${fallbackText}`.toUpperCase();

  const checkExplicit = (str: string): Position | null => {
    const s = str.trim().toUpperCase();
    if (!s) return null;
    if (s === 'UTG+1' || s === 'UTG1' || s === 'EP') return 'UTG+1';
    if (s === 'UTG+2' || s === 'UTG2' || s === 'MP' || s === 'MP1' || s === 'MP2' || s === 'LJ' || s === 'LOJACK') return 'LJ';
    if (s === 'UTG' || s === 'UNDER THE GUN') return 'UTG';
    if (s === 'HJ' || s === 'HIJACK') return 'HJ';
    if (s === 'CO' || s === 'CUTOFF' || s === 'CUT OFF') return 'CO';
    if (s === 'BTN' || s === 'BU' || s === 'BUTTON' || s === 'DEALER') return 'BTN';
    if (s === 'SB' || s === 'SMALL BLIND') return 'SB';
    if (s === 'BB' || s === 'BIG BLIND') return 'BB';
    if (s === 'STR' || s === 'STRADDLE') return 'UTG';
    return null;
  };

  const direct = checkExplicit(raw || '');
  if (direct) return direct;

  if (/\bUTG\s*\+\s*1\b/.test(combined)) return 'UTG+1';
  if (/\b(UTG\s*\+\s*2|LOJACK|\bLJ\b|\bMP\b)\b/.test(combined)) return 'LJ';
  if (/\b(UTG|UNDER THE GUN)\b/.test(combined)) return 'UTG';
  if (/\b(HIJACK|\bHJ\b)\b/.test(combined)) return 'HJ';
  if (/\b(CUTOFF|CUT OFF|\bCO\b)\b/.test(combined)) return 'CO';
  if (/\b(BUTTON|\bBTN\b|\bBU\b)\b/.test(combined)) return 'BTN';
  if (/\b(SMALL BLIND|\bSB\b)\b/.test(combined)) return 'SB';
  if (/\b(BIG BLIND|\bBB\b)\b/.test(combined)) return 'BB';

  return 'CO';
}

function normalizeRankChar(ch: string): Rank | null {
  const u = ch.toUpperCase();
  if (VALID_RANKS.includes(u as Rank)) return u as Rank;
  return null;
}

function parseExplicitCardsFromText(raw: string): Card[] {
  if (!raw) return [];
  const normalized = normalizeCardEmojis(raw).replace(/10([shdc])/gi, 'T$1');
  const matches = normalized.match(/\b([AKQJT2-9][shdc])\b/gi);
  if (!matches) return [];
  const cards: Card[] = [];
  const seen = new Set<string>();
  for (const m of matches) {
    const c = parseCard(m);
    if (c) {
      const key = `${c.rank}${c.suit}`;
      if (!seen.has(key)) {
        seen.add(key);
        cards.push(c);
      }
    }
  }
  return cards;
}

function parseShorthandHeroCards(text: string, blockedKeys = new Set<string>()): [Card, Card] | null {
  if (!text) return null;

  // 1. Try explicit suited cards first (e.g., "K♠ K♦", "A♥ Q♦", "As Kh")
  const explicit = parseExplicitCardsFromText(text);
  if (explicit.length >= 2) {
    return [explicit[0], explicit[1]];
  }

  // 2. Try standard shorthand like KJs, AQo, KK, 98s, JTs, TT, 77
  // Guard against common lowercase English words like "at", "as", "to", "in"
  const tokens = text.split(/[\s,;/()]+/).filter(Boolean);
  for (const rawTok of tokens) {
    const tok = rawTok.replace(/^[^A-Za-z0-9]+|[^A-Za-z0-9]+$/g, '');
    if (!tok) continue;
    const lower = tok.toLowerCase();
    if (lower === 'at' || lower === 'as' || lower === 'to' || lower === 'so' || lower === 'co' || lower === 'bb' || lower === 'sb') {
      continue;
    }

    // Match e.g. AKs, AQo, JTs, 98s, KK, 77, A5s, T9o
    const m = tok.match(/^(10|[AKQJT2-9])(10|[AKQJT2-9])([so])?$/i);
    if (!m) continue;

    // Require uppercase for non-numeric 2-letter combos without s/o (e.g. "AK", "KK", "QJ", not "at")
    const r1Raw = m[1] === '10' ? 'T' : m[1];
    const r2Raw = m[2] === '10' ? 'T' : m[2];
    const suitedFlag = m[3]?.toLowerCase();

    const bothLetters = /[a-zA-Z]/.test(r1Raw) && /[a-zA-Z]/.test(r2Raw);
    if (bothLetters && !suitedFlag && tok !== tok.toUpperCase()) {
      continue;
    }

    const r1 = normalizeRankChar(r1Raw);
    const r2 = normalizeRankChar(r2Raw);
    if (!r1 || !r2) continue;

    const suits: Suit[] = ['s', 'h', 'd', 'c'];
    if (r1 === r2) {
      // Pocket pair -> two distinct non-blocked suits
      const avail = suits.filter(s => !blockedKeys.has(`${r1}${s}`));
      if (avail.length >= 2) {
        return [{ rank: r1, suit: avail[0] }, { rank: r2, suit: avail[1] }];
      }
      return [{ rank: r1, suit: 's' }, { rank: r2, suit: 'd' }];
    }

    if (suitedFlag === 's') {
      for (const s of suits) {
        if (!blockedKeys.has(`${r1}${s}`) && !blockedKeys.has(`${r2}${s}`)) {
          return [{ rank: r1, suit: s }, { rank: r2, suit: s }];
        }
      }
      return [{ rank: r1, suit: 's' }, { rank: r2, suit: 's' }];
    }

    // Offsuit / unspecified -> pick two distinct non-blocked suits
    for (const s1 of suits) {
      for (const s2 of suits) {
        if (s1 === s2) continue;
        if (!blockedKeys.has(`${r1}${s1}`) && !blockedKeys.has(`${r2}${s2}`)) {
          return [{ rank: r1, suit: s1 }, { rank: r2, suit: s2 }];
        }
      }
    }
    return [{ rank: r1, suit: 's' }, { rank: r2, suit: 'd' }];
  }

  return null;
}

function detectPreflopFlags(row: SupabaseHandRow): {
  vpip: boolean;
  pfr: boolean;
  threeBet: boolean;
  isIso: boolean;
  isFlat: boolean;
  potType: PotType;
} {
  const combined = `${row.tag || ''} ${row.headline || ''} ${row.preflop_action || ''}`;
  const lower = combined.toLowerCase();

  const threeBet =
    /\b(3\s*-?\s*bet|3b\b|3!|three\s*-?\s*bet|squeeze)\b/i.test(combined) ||
    /hero\s+raises?\s+to\s+\$?\d+.*calls/i.test(lower);
  const fourBet = /\b(4\s*-?\s*bet|4b\b|4!|four\s*-?\s*bet)\b/i.test(combined);
  const isIso = /\b(iso|isos|isolated|isolates)\b/i.test(combined);
  const isFlat = /\b(flat|flats|flatted|call|calls|called|defend|defends|defended|limp|limps|limped)\b/i.test(combined);
  const hasRaiseKeyword = /\b(open|opens|opened|iso|isos|isolated|raise|raises|raised|3\s*-?\s*bet|3!|4\s*-?\s*bet|4!|rfi|bet|bets|squeeze)\b/i.test(combined);

  const pfr = Boolean(row.pfr) || threeBet || fourBet || isIso || (hasRaiseKeyword && !/\b(flat|limp|cold\s+call)\b/i.test(lower));
  const vpip = row.vpip !== false;

  let potType: PotType = 'SRP';
  if (fourBet) potType = '4BP';
  else if (threeBet) potType = '3BP';
  else if (!pfr && /\blimp/i.test(lower)) potType = 'LIMPED';

  return { vpip, pfr, threeBet, isIso, isFlat, potType };
}

function isRichHandHistoryText(text: string): boolean {
  if (!text || text.length < 70) return false;
  const hasPreflop = /\bpreflop\s*:/i.test(text) || /PokerStars\s+Hand\s+#/i.test(text);
  const hasFlopOrStreet = /\bflop\b/i.test(text) || /\bturn\b/i.test(text) || /\briver\b/i.test(text);
  const hasAmounts = /\$\d+/.test(text);
  return (hasPreflop && (hasFlopOrStreet || hasAmounts));
}

function buildCombinedLiveTextFromRow(row: SupabaseHandRow, stakesLabel: string): string | null {
  // Check if tag or headline itself is a pasted full hand history (like Gemini Live Cash format)
  if (isRichHandHistoryText(row.tag || '')) {
    return (row.tag || '').trim();
  }
  if (isRichHandHistoryText(row.headline || '')) {
    return (row.headline || '').trim();
  }

  // Or if structured street fields exist
  const hasStreets = Boolean(row.preflop_action && (row.flop_action || row.turn_action || row.river_action));
  if (!hasStreets) return null;

  const lines: string[] = [];
  const heroPos = normalizePosition(row.hero_position, row.tag || '');
  const heroCards = row.hero_cards || '';
  const eff = row.effective_stacks || '$300';
  lines.push(`${stakesLabel} – Live Cash ${heroPos} / ${heroCards} / ${eff}`);
  if (row.villains_detail) lines.push(`Villains: ${row.villains_detail}`);
  if (row.preflop_action) lines.push(`Preflop: ${row.preflop_action}`);
  if (row.flop_action) lines.push(row.flop_action.toLowerCase().startsWith('flop') ? row.flop_action : `Flop: ${row.flop_action}`);
  if (row.turn_action) lines.push(row.turn_action.toLowerCase().startsWith('turn') ? row.turn_action : `Turn: ${row.turn_action}`);
  if (row.river_action) lines.push(row.river_action.toLowerCase().startsWith('river') ? row.river_action : `River: ${row.river_action}`);
  if (row.pot_size) lines.push(`Total Pot: $${row.pot_size}`);
  if (row.hand_result) lines.push(`Result: ${row.hand_result}`);
  return lines.join('\n');
}

function formatOutcomeTags(outcome?: string | null, flags?: ReturnType<typeof detectPreflopFlags>): string[] {
  const tags: string[] = ['Table Mate', 'Live Cash'];
  if (flags?.threeBet) tags.push('3BP');
  else if (flags?.isIso) tags.push('ISO');
  else if (flags?.pfr) tags.push('PFR');
  else if (flags?.isFlat) tags.push('Flat / Call');

  const normOutcome = (outcome || '').toLowerCase();
  if (normOutcome === 'whiffed') tags.push('Whiffed');
  else if (normOutcome === 'wonpreflop') tags.push('Won Preflop');
  else if (normOutcome === 'won') tags.push('Won');
  else if (normOutcome === 'lost') tags.push('Lost');

  return Array.from(new Set(tags));
}

function buildSynthesizedQuickLogHand(
  row: SupabaseHandRow,
  session: SupabaseSessionRow,
  sessionId: string,
  sessionName: string,
  handIndex: number
): HandRecord {
  const { smallBlind, bigBlind, stakesLabel } = parseStakes(session.game);
  const effStack = parseEffectiveStackUSD(row.effective_stacks, session.buy_in, bigBlind);
  const effStackBB = Math.round((effStack / bigBlind) * 10) / 10;

  const flags = detectPreflopFlags(row);
  const heroPosition = normalizePosition(row.hero_position, `${row.tag || ''} ${row.headline || ''}`);

  // Parse board cards if any exist in flop/turn/river text
  const flopCards = parseExplicitCardsFromText(row.flop_action || '').slice(0, 3);
  const turnCard = parseExplicitCardsFromText(row.turn_action || '')[0] || null;
  const riverCard = parseExplicitCardsFromText(row.river_action || '')[0] || null;

  const board: Card[] = [];
  const blocked = new Set<string>();
  if (flopCards.length === 3) {
    flopCards.forEach(c => {
      board.push(c);
      blocked.add(`${c.rank}${c.suit}`);
    });
    if (turnCard && !blocked.has(`${turnCard.rank}${turnCard.suit}`)) {
      board.push(turnCard);
      blocked.add(`${turnCard.rank}${turnCard.suit}`);
    }
    if (riverCard && !blocked.has(`${riverCard.rank}${riverCard.suit}`)) {
      board.push(riverCard);
      blocked.add(`${riverCard.rank}${riverCard.suit}`);
    }
  }

  let hasKnownHeroCards = true;
  let heroCards =
    parseShorthandHeroCards(row.hero_cards || '', blocked) ||
    parseShorthandHeroCards(row.tag || '', blocked) ||
    parseShorthandHeroCards(row.headline || '', blocked);

  if (!heroCards) {
    hasKnownHeroCards = false;
    // Safe fallback non-colliding cards
    const fallbackA: Card = !blocked.has('As') ? { rank: 'A', suit: 's' } : { rank: 'A', suit: 'h' };
    const fallbackB: Card = !blocked.has('Kd') ? { rank: 'K', suit: 'd' } : { rank: 'K', suit: 'c' };
    heroCards = [fallbackA, fallbackB];
  }

  // Build 8-max players aligned to normalizeHandRecord's exact order:
  // Seat 1=BTN, 2=SB, 3=BB, 4=UTG, 5=UTG+1, 6=LJ, 7=HJ, 8=CO
  const players: Player[] = EIGHT_MAX_ORDER.map((pos, idx) => {
    const isHero = pos === heroPosition;
    return {
      id: isHero ? `p_hero_${row.id}` : `p_${pos.toLowerCase()}_${row.id}`,
      name: isHero ? 'Hero' : pos,
      position: pos,
      seatNumber: idx + 1,
      chipStack: effStack,
      chipStackBB: effStackBB,
      isHero,
      cards: isHero ? heroCards : null,
      archetype: isHero ? 'TAG' : 'STANDARD REC'
    };
  });

  const seatOf = (pos: Position) => players.find(p => p.position === pos)!.seatNumber;
  const heroSeat = seatOf(heroPosition);

  // Pick a sensible villain position for the action timeline
  let villainPos: Position = normalizePosition(row.villain_position, '');
  if (!row.villain_position || villainPos === heroPosition) {
    if (heroPosition === 'BB') villainPos = 'BTN';
    else if (heroPosition === 'SB') villainPos = 'BB';
    else if (heroPosition === 'BTN') villainPos = flags.threeBet ? 'CO' : 'BB';
    else villainPos = 'BB';
  }
  const villainSeat = seatOf(villainPos);

  const actions: HandAction[] = [];
  let actSeq = 1;
  let pot = 0;

  const pushAct = (
    street: 'preflop' | 'flop' | 'turn' | 'river',
    pos: Position,
    actionType: HandAction['actionType'],
    amount: number,
    description: string
  ) => {
    const pl = players.find(p => p.position === pos)!;
    pot += amount;
    actions.push({
      id: `tm_act_${row.id}_${actSeq++}`,
      street,
      playerSeat: pl.seatNumber,
      playerPosition: pos,
      playerName: pl.name,
      actionType,
      amount: Math.round(amount * 100) / 100,
      amountBB: Math.round((amount / bigBlind) * 10) / 10,
      potAfter: Math.round(pot * 100) / 100,
      potAfterBB: Math.round((pot / bigBlind) * 10) / 10,
      isHero: pl.isHero,
      description
    });
  };

  // Post blinds
  pushAct('preflop', 'SB', 'post_sb', smallBlind, `${heroPosition === 'SB' ? 'Hero' : 'SB'} posts $${smallBlind}`);
  pushAct('preflop', 'BB', 'post_bb', bigBlind, `${heroPosition === 'BB' ? 'Hero' : 'BB'} posts $${bigBlind}`);

  const openSize = bigBlind * 4; // typical live cash open
  const threeBetSize = bigBlind * 12;
  let heroInvested = heroPosition === 'SB' ? smallBlind : heroPosition === 'BB' ? bigBlind : 0;

  if (flags.threeBet) {
    // Villain opens, Hero 3-bets
    const vContrib = villainPos === 'BB' ? openSize - bigBlind : villainPos === 'SB' ? openSize - smallBlind : openSize;
    pushAct('preflop', villainPos, 'raise', Math.max(0, vContrib), `${villainPos} opens to $${openSize}`);
    const hContrib = Math.max(0, threeBetSize - heroInvested);
    heroInvested = threeBetSize;
    pushAct('preflop', heroPosition, 'raise', hContrib, `Hero 3-bets to $${threeBetSize}`);
  } else if (flags.isIso) {
    // Villain limps, Hero isolates
    if (villainPos !== 'BB') {
      const vLimp = villainPos === 'SB' ? bigBlind - smallBlind : bigBlind;
      pushAct('preflop', villainPos, 'call', Math.max(0, vLimp), `${villainPos} limps $${bigBlind}`);
    }
    const isoSize = bigBlind * 5;
    const hContrib = Math.max(0, isoSize - heroInvested);
    heroInvested = isoSize;
    pushAct('preflop', heroPosition, 'raise', hContrib, `Hero isolates to $${isoSize}`);
  } else if (flags.pfr) {
    const hContrib = Math.max(0, openSize - heroInvested);
    heroInvested = openSize;
    pushAct('preflop', heroPosition, 'raise', hContrib, `Hero opens to $${openSize}`);
  } else {
    // Hero flats/calls
    const vContrib = villainPos === 'BB' ? 0 : villainPos === 'SB' ? openSize - smallBlind : openSize;
    if (vContrib > 0) {
      pushAct('preflop', villainPos, 'raise', vContrib, `${villainPos} raises to $${openSize}`);
      const hContrib = Math.max(0, openSize - heroInvested);
      heroInvested = openSize;
      pushAct('preflop', heroPosition, 'call', hContrib, `Hero calls $${openSize}`);
    } else {
      const hContrib = Math.max(0, bigBlind - heroInvested);
      heroInvested = bigBlind;
      pushAct('preflop', heroPosition, 'call', hContrib, `Hero calls $${bigBlind}`);
    }
  }

  const normOutcome = (row.outcome || '').toLowerCase();
  const won = normOutcome === 'won' || normOutcome === 'wonpreflop';
  const isWhiffed = normOutcome === 'whiffed';

  if (normOutcome === 'wonpreflop') {
    pushAct('preflop', villainPos, 'fold', 0, `${villainPos} folds — Hero wins preflop`);
  } else {
    // Villain calls preflop if Hero was the aggressor
    if (flags.pfr || flags.threeBet || flags.isIso) {
      const targetCall = flags.threeBet ? threeBetSize : flags.isIso ? bigBlind * 5 : openSize;
      const vAlready = villainPos === 'BB' ? bigBlind : villainPos === 'SB' ? smallBlind : flags.threeBet ? openSize : flags.isIso ? bigBlind : 0;
      const vCall = Math.max(0, targetCall - vAlready);
      pushAct('preflop', villainPos, 'call', vCall, `${villainPos} calls $${vCall}`);
    }

    if (isWhiffed) {
      // User's exact rule: Whiffed = Hero puts $0 more in postflop and gives up (loss of preflop investment)
      const flopBet = Math.round(pot * 0.5);
      pushAct('flop', villainPos, 'bet', flopBet, `${villainPos} bets $${flopBet}`);
      pushAct('flop', heroPosition, 'fold', 0, `Hero whiffs flop ($0 postflop) and folds`);
    } else if (won) {
      const cbet = Math.round(pot * 0.5);
      pushAct('flop', heroPosition, 'bet', cbet, `Hero bets $${cbet} (${row.tag || 'Won pot'})`);
      heroInvested += cbet;
      pushAct('flop', villainPos, 'fold', 0, `${villainPos} folds — Hero wins pot`);
    } else {
      const flopBet = Math.round(pot * 0.6);
      pushAct('flop', villainPos, 'bet', flopBet, `${villainPos} bets $${flopBet}`);
      pushAct('flop', heroPosition, 'fold', 0, `Hero folds (${row.tag || 'Lost pot'})`);
    }
  }

  const finalPot = row.pot_size && row.pot_size > 0 ? Number(row.pot_size) : Math.round(pot * 100) / 100;
  let netResult = 0;
  if (typeof row.profit_loss === 'number' && !Number.isNaN(row.profit_loss) && row.profit_loss !== 0) {
    netResult = row.profit_loss;
  } else if (won) {
    netResult = Math.max(bigBlind, Math.round((finalPot - heroInvested) * 100) / 100);
  } else {
    netResult = -Math.max(bigBlind, Math.round(heroInvested * 100) / 100);
  }

  const tags = formatOutcomeTags(row.outcome, flags);
  tags.push('Quick Log');
  if (!hasKnownHeroCards) tags.push('No Cards Logged');

  const noteParts: string[] = [];
  if (row.tag) noteParts.push(`Table Mate Log: ${row.tag}`);
  if (row.headline && row.headline !== row.tag) noteParts.push(row.headline);
  if (isWhiffed) {
    noteParts.push('Outcome: Whiffed — Hero entered preflop, missed the flop, put $0 in postflop, and gave up (counted as a loss).');
  } else if (normOutcome === 'wonpreflop') {
    noteParts.push('Outcome: Won Preflop.');
  }
  if (row.preflop_action) noteParts.push(`Preflop: ${row.preflop_action}`);
  if (row.flop_action) noteParts.push(`Flop: ${row.flop_action}`);
  if (row.turn_action) noteParts.push(`Turn: ${row.turn_action}`);
  if (row.river_action) noteParts.push(`River: ${row.river_action}`);
  if (row.hand_result) noteParts.push(`Result: ${row.hand_result}`);
  if (row.hand_notes) noteParts.push(row.hand_notes);

  const dateStr = (row.created_at || session.created_at || new Date().toISOString()).split('T')[0];

  return {
    id: `tm_${row.id}`,
    handNumber: `TM-${row.id.slice(0, 6).toUpperCase()}`,
    sessionId,
    sessionName,
    date: dateStr,
    room: session.venue || 'Live Cash',
    stakes: stakesLabel,
    smallBlind,
    bigBlind,
    tableSize: '8-max',
    heroSeat,
    heroPosition,
    heroCards,
    board,
    flop: flopCards.length === 3 ? [flopCards[0], flopCards[1], flopCards[2]] : null,
    turn: flopCards.length === 3 ? turnCard : null,
    river: flopCards.length === 3 && turnCard ? riverCard : null,
    potType: flags.potType,
    totalPot: finalPot,
    totalPotBB: Math.round((finalPot / bigBlind) * 10) / 10,
    effectiveStack: effStack,
    effectiveStackBB: effStackBB,
    netResult: Math.round(netResult * 100) / 100,
    netResultBB: Math.round((netResult / bigBlind) * 10) / 10,
    won,
    analyzed: false,
    vpip: flags.vpip,
    pfr: flags.pfr,
    threeBet: flags.threeBet,
    tags: Array.from(new Set(tags)),
    notes: noteParts.join('\n'),
    players,
    actions,
    showdownCards: {},
    winners: won
      ? [{ name: 'Hero', position: heroPosition, amount: finalPot }]
      : [{ name: villainPos, position: villainPos, amount: finalPot }],
    needsDetails: true
  };
}

/**
 * Identifies VPIP hands that were quick-logged without a full multi-street hand history attached.
 */
export function isHandMissingDetails(hand: HandRecord): boolean {
  if (hand.needsDetails === false) return false;
  if (hand.tags?.includes('Detailed Log') || hand.tags?.includes('Full History')) return false;
  if (hand.needsDetails === true) return true;
  if (hand.vpip && (hand.tags?.includes('Quick Log') || (hand.id.startsWith('tm_') && !hand.flop))) {
    return true;
  }
  return false;
}

export function convertSupabaseHandToHandRecord(
  row: SupabaseHandRow,
  session: SupabaseSessionRow,
  sessionId: string,
  sessionName: string,
  handIndex: number
): HandRecord | null {
  if (isNoVpipRow(row)) return null;

  const { smallBlind, bigBlind, stakesLabel } = parseStakes(session.game);
  const flags = detectPreflopFlags(row);
  const richText = buildCombinedLiveTextFromRow(row, stakesLabel);

  if (richText) {
    try {
      const parsed = parseSingleHand(richText, sessionId, sessionName, handIndex, session.venue || 'Live Cash');
      if (
        parsed &&
        parsed.players &&
        parsed.players.length >= 2 &&
        parsed.actions &&
        parsed.actions.length >= 2 &&
        parsed.heroCards &&
        parsed.heroCards.length === 2
      ) {
        const dateStr = (row.created_at || session.created_at || new Date().toISOString()).split('T')[0];
        const outcomeTags = formatOutcomeTags(row.outcome, flags);
        const mergedTags = Array.from(new Set([...(parsed.tags || []), ...outcomeTags, 'Detailed Log']));
        const normOutcome = (row.outcome || '').toLowerCase();
        const isWhiffed = normOutcome === 'whiffed';

        return {
          ...parsed,
          id: `tm_${row.id}`,
          handNumber: `TM-${row.id.slice(0, 6).toUpperCase()}`,
          sessionId,
          sessionName,
          date: dateStr,
          room: session.venue || parsed.room || 'Live Cash',
          stakes: parsed.stakes || stakesLabel,
          smallBlind: parsed.smallBlind || smallBlind,
          bigBlind: parsed.bigBlind || bigBlind,
          vpip: flags.vpip,
          pfr: flags.pfr,
          threeBet: flags.threeBet || parsed.threeBet,
          won: isWhiffed ? false : parsed.won,
          tags: mergedTags,
          notes: [row.headline && row.headline !== row.tag ? row.headline : '', row.hand_notes || '', parsed.notes || '']
            .filter(Boolean)
            .join('\n'),
          needsDetails: false
        };
      }
    } catch (err) {
      console.warn('Fallback to synthesized Table Mate hand for', row.id, err);
    }
  }

  return buildSynthesizedQuickLogHand(row, session, sessionId, sessionName, handIndex);
}

export function computeDurationMinutes(
  createdAt?: string | null,
  endedAt?: string | null,
  status?: string | null,
  plannedLengthMinutes?: number | null,
  rawHands?: SupabaseHandRow[]
): number {
  if (!createdAt) return 0;
  const start = new Date(createdAt).getTime();
  if (Number.isNaN(start)) return 0;

  if (endedAt) {
    const end = new Date(endedAt).getTime();
    if (!Number.isNaN(end) && end > start) {
      return Math.round((end - start) / 60000);
    }
  }

  // Only treat missing ended_at as live-running if status is active/live AND started within 24h
  const normStatus = (status || '').toLowerCase();
  const isActivelyLive = normStatus === 'active' || normStatus === 'live';
  const elapsedFromNow = Math.round((Date.now() - start) / 60000);
  if (isActivelyLive && elapsedFromNow > 0 && elapsedFromNow < 24 * 60) {
    return elapsedFromNow;
  }

  // Fallback for legacy ended sessions missing ended_at: check latest logged hand timestamp first
  if (rawHands && rawHands.length > 0) {
    let latestMs = start;
    for (const h of rawHands) {
      if (h.created_at) {
        const t = new Date(h.created_at).getTime();
        if (!Number.isNaN(t) && t > latestMs && t - start < 24 * 3600 * 1000) {
          latestMs = t;
        }
      }
    }
    const spanMin = Math.round((latestMs - start) / 60000);
    if (spanMin >= 5) return spanMin;
  }

  if (plannedLengthMinutes && plannedLengthMinutes > 0 && plannedLengthMinutes <= 720) {
    return Math.round(plannedLengthMinutes);
  }
  return 0;
}

export async function fetchAndConvertTableMateData(
  supabaseUrl = DEFAULT_SUPABASE_URL,
  supabaseAnonKey = DEFAULT_SUPABASE_ANON_KEY,
  accessToken?: string | null
): Promise<TableMateSyncSummary> {
  const cleanUrl = (supabaseUrl || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
  const cleanKey = (supabaseAnonKey || DEFAULT_SUPABASE_ANON_KEY).trim();

  if (!cleanUrl || !cleanKey) {
    throw new Error('Supabase URL and Publishable Key are required.');
  }
  if (!accessToken) {
    throw new Error('Please sign in to sync your private Table Mate cloud sessions.');
  }

  const endpoint = `${cleanUrl}/rest/v1/sessions?select=*,hands(*),check_ins(*)&order=created_at.desc`;
  const response = await fetch(endpoint, {
    method: 'GET',
    headers: {
      apikey: cleanKey,
      Authorization: `Bearer ${accessToken}`,
      Accept: 'application/json'
    }
  });

  if (!response.ok) {
    const errText = await response.text().catch(() => '');
    throw new Error(`Supabase sync failed (${response.status}): ${errText.slice(0, 140) || response.statusText}`);
  }

  const rows: SupabaseSessionRow[] = await response.json();
  const sessions: Session[] = [];
  const allHands: HandRecord[] = [];
  let totalCheckIns = 0;

  for (const sRow of rows) {
    const sessionId = `tm_session_${sRow.id}`;
    const { bigBlind, stakesLabel } = parseStakes(sRow.game);
    const dateStr = (sRow.created_at || new Date().toISOString()).split('T')[0];
    const venue = (sRow.venue || 'Live Poker').trim();
    const sessionName = `${venue} ${stakesLabel} (${dateStr})`;

    const rawHands = Array.isArray(sRow.hands) ? sRow.hands : [];
    const sortedRawHands = [...rawHands].sort((a, b) => {
      const ta = a.created_at ? new Date(a.created_at).getTime() : 0;
      const tb = b.created_at ? new Date(b.created_at).getTime() : 0;
      return tb - ta;
    });

    const convertedHands: HandRecord[] = [];
    let vpipCount = 0;
    let pfrCount = 0;
    let wonCount = 0;
    let lostCount = 0;
    let whiffedCount = 0;
    let wonPreflopCount = 0;

    sortedRawHands.forEach((hRow, idx) => {
      const converted = convertSupabaseHandToHandRecord(hRow, sRow, sessionId, sessionName, idx + 1);
      if (!converted) return;
      convertedHands.push(converted);
      if (converted.vpip) vpipCount += 1;
      if (converted.pfr) pfrCount += 1;

      const normOut = (hRow.outcome || '').toLowerCase();
      if (normOut === 'whiffed') whiffedCount += 1;
      else if (normOut === 'wonpreflop') {
        wonPreflopCount += 1;
        wonCount += 1;
      } else if (normOut === 'won') {
        wonCount += 1;
      } else if (normOut === 'lost') {
        lostCount += 1;
      } else if (converted.won) {
        wonCount += 1;
      } else {
        lostCount += 1;
      }
    });

    allHands.push(...convertedHands);

    const checkIns: TableMateCheckIn[] = (Array.isArray(sRow.check_ins) ? sRow.check_ins : [])
      .map(ci => ({
        id: ci.id,
        sessionId,
        number: ci.number || 0,
        mentalState: ci.mental_state || 'Unspecified',
        answeredAt: ci.answered_at,
        scheduledAt: ci.scheduled_at
      }))
      .sort((a, b) => (a.number || 0) - (b.number || 0));
    totalCheckIns += checkIns.length;

    const buyIn = Number(sRow.buy_in || 0);
    const cashOut = sRow.cash_out !== null && sRow.cash_out !== undefined ? Number(sRow.cash_out) : buyIn;
    const netUSD = Math.round((cashOut - buyIn) * 100) / 100;
    const netBB = Math.round((netUSD / bigBlind) * 10) / 10;
    const durationMinutes = computeDurationMinutes(
      sRow.created_at,
      sRow.ended_at,
      sRow.status,
      sRow.planned_length_minutes,
      rawHands
    );

    sessions.push({
      id: sessionId,
      name: sessionName,
      date: dateStr,
      room: venue,
      stakes: sRow.game || stakesLabel,
      handCount: convertedHands.length,
      netResultBB: netBB,
      netResultUSD: netUSD,
      source: 'tablemate',
      buyIn,
      cashOut,
      createdAt: sRow.created_at || undefined,
      endedAt: sRow.ended_at || null,
      durationMinutes,
      status: sRow.status || 'ended',
      handsPerHour: sRow.hands_per_hour || 30,
      manualHandsDealt: sRow.manual_hands_dealt ?? null,
      vpipHandsCount: vpipCount,
      pfrHandsCount: pfrCount,
      wonHandsCount: wonCount,
      lostHandsCount: lostCount,
      whiffedHandsCount: whiffedCount,
      wonPreflopCount,
      checkIns
    });
  }

  return {
    sessions,
    hands: allHands,
    sessionsCount: sessions.length,
    handsCount: allHands.length,
    checkInsCount: totalCheckIns,
    syncedAt: new Date().toISOString()
  };
}

/**
 * Best-effort cloud sync when the user fills in full hand details for a synced Table Mate hand.
 */
export async function syncEnrichedHandToSupabase(
  hand: HandRecord,
  rawFullHistoryText: string,
  supabaseUrl = DEFAULT_SUPABASE_URL,
  supabaseAnonKey = DEFAULT_SUPABASE_ANON_KEY,
  accessToken?: string | null
): Promise<boolean> {
  if (!hand.id.startsWith('tm_')) return false;
  if (!accessToken) return false;
  const rawUuid = hand.id.replace(/^tm_/, '');
  const cleanUrl = (supabaseUrl || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
  const cleanKey = (supabaseAnonKey || DEFAULT_SUPABASE_ANON_KEY).trim();
  if (!cleanUrl || !cleanKey || !rawUuid) return false;

  const suitSym = (s: Suit) => (s === 's' ? '♠' : s === 'h' ? '♥' : s === 'd' ? '♦' : '♣');
  const heroCardsStr = `${hand.heroCards[0].rank}${suitSym(hand.heroCards[0].suit)} ${hand.heroCards[1].rank}${suitSym(hand.heroCards[1].suit)}`;

  const streetSummary = (street: 'preflop' | 'flop' | 'turn' | 'river') => {
    const acts = hand.actions.filter(a => a.street === street && a.playerName !== 'Dealer');
    return acts.map(a => a.description).join(' / ');
  };

  const flopPrefix = hand.flop
    ? `Flop ${hand.flop.map(c => `${c.rank}${c.suit}`).join(' ')}. `
    : '';
  const turnPrefix = hand.turn ? `Turn ${hand.turn.rank}${hand.turn.suit}. ` : '';
  const riverPrefix = hand.river ? `River ${hand.river.rank}${hand.river.suit}. ` : '';

  const payload: Record<string, unknown> = {
    hero_position: hand.heroPosition,
    hero_cards: heroCardsStr,
    pot_size: hand.totalPot,
    profit_loss: hand.netResult,
    effective_stacks: `$${Math.round(hand.effectiveStack)}`,
    preflop_action: streetSummary('preflop') || null,
    flop_action: flopPrefix || streetSummary('flop') ? `${flopPrefix}${streetSummary('flop')}`.trim() : null,
    turn_action: turnPrefix || streetSummary('turn') ? `${turnPrefix}${streetSummary('turn')}`.trim() : null,
    river_action: riverPrefix || streetSummary('river') ? `${riverPrefix}${streetSummary('river')}`.trim() : null,
    hand_notes: hand.notes || null,
    headline: rawFullHistoryText.trim().slice(0, 2000) || hand.notes || null
  };

  try {
    const res = await fetch(`${cleanUrl}/rest/v1/hands?id=eq.${encodeURIComponent(rawUuid)}`, {
      method: 'PATCH',
      headers: {
        apikey: cleanKey,
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        Prefer: 'return=minimal'
      },
      body: JSON.stringify(payload)
    });
    return res.ok;
  } catch (err) {
    console.warn('Could not PATCH enriched hand to Supabase (saved locally in IndexedDB):', err);
    return false;
  }
}

/**
 * Best-effort cloud INSERT when a user adds or moves a hand into an existing Table Mate cloud session.
 * Returns the created Supabase row UUID so the local hand can adopt `tm_<uuid>` and stay deduplicated.
 */
export async function insertHandIntoSupabaseSession(
  hand: HandRecord,
  targetSessionId: string,
  rawFullHistoryText = '',
  supabaseUrl = DEFAULT_SUPABASE_URL,
  supabaseAnonKey = DEFAULT_SUPABASE_ANON_KEY,
  accessToken?: string | null,
  userId?: string | null
): Promise<string | null> {
  if (!targetSessionId.startsWith('tm_session_')) return null;
  if (!accessToken) return null;
  const sessionUuid = targetSessionId.replace(/^tm_session_/, '');
  const cleanUrl = (supabaseUrl || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
  const cleanKey = (supabaseAnonKey || DEFAULT_SUPABASE_ANON_KEY).trim();
  if (!cleanUrl || !cleanKey || !sessionUuid) return null;

  const suitSym = (s: Suit) => (s === 's' ? '♠' : s === 'h' ? '♥' : s === 'd' ? '♦' : '♣');
  const heroCardsStr = `${hand.heroCards[0].rank}${suitSym(hand.heroCards[0].suit)} ${hand.heroCards[1].rank}${suitSym(hand.heroCards[1].suit)}`;

  const streetSummary = (street: 'preflop' | 'flop' | 'turn' | 'river') => {
    const acts = hand.actions.filter(a => a.street === street && a.playerName !== 'Dealer');
    return acts.map(a => a.description).join(' / ');
  };

  const flopPrefix = hand.flop
    ? `Flop ${hand.flop.map(c => `${c.rank}${c.suit}`).join(' ')}. `
    : '';
  const turnPrefix = hand.turn ? `Turn ${hand.turn.rank}${hand.turn.suit}. ` : '';
  const riverPrefix = hand.river ? `River ${hand.river.rank}${hand.river.suit}. ` : '';

  const outcomeStr = hand.tags?.includes('Whiffed')
    ? 'whiffed'
    : hand.won
    ? hand.board.length === 0
      ? 'wonPreflop'
      : 'won'
    : 'lost';

  const payload: Record<string, unknown> = {
    session_id: sessionUuid,
    tag: `${hand.heroCards[0].rank}${hand.heroCards[1].rank} ${hand.heroPosition}`,
    hero_position: hand.heroPosition,
    hero_cards: heroCardsStr,
    headline: (rawFullHistoryText || hand.notes || `${heroCardsStr} ${hand.heroPosition}`).trim().slice(0, 2000),
    pot_size: hand.totalPot,
    profit_loss: hand.netResult,
    effective_stacks: `$${Math.round(hand.effectiveStack)}`,
    preflop_action: streetSummary('preflop') || null,
    flop_action: flopPrefix || streetSummary('flop') ? `${flopPrefix}${streetSummary('flop')}`.trim() : null,
    turn_action: turnPrefix || streetSummary('turn') ? `${turnPrefix}${streetSummary('turn')}`.trim() : null,
    river_action: riverPrefix || streetSummary('river') ? `${riverPrefix}${streetSummary('river')}`.trim() : null,
    hand_notes: hand.notes || null,
    outcome: outcomeStr,
    vpip: hand.vpip ?? true,
    pfr: hand.pfr ?? false
  };
  if (userId) {
    payload.user_id = userId;
  }

  try {
    const res = await fetch(`${cleanUrl}/rest/v1/hands`, {
      method: 'POST',
      headers: {
        apikey: cleanKey,
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        Prefer: 'return=representation'
      },
      body: JSON.stringify(payload)
    });
    if (!res.ok) return null;
    const rows = await res.json();
    const createdId = Array.isArray(rows) ? rows[0]?.id : rows?.id;
    return typeof createdId === 'string' && createdId.length > 0 ? createdId : null;
  } catch (err) {
    console.warn('Could not INSERT hand into Supabase session (saved locally in IndexedDB):', err);
    return null;
  }
}

/**
 * Upsert a Live PWA Session into Supabase (`public.sessions`) under the signed-in user's account.
 */
export async function upsertLiveSessionToSupabase(
  session: Session,
  supabaseUrl = DEFAULT_SUPABASE_URL,
  supabaseAnonKey = DEFAULT_SUPABASE_ANON_KEY,
  accessToken?: string | null,
  userId?: string | null
): Promise<boolean> {
  if (!session.id.startsWith('tm_session_')) return false;
  if (!accessToken) return false;
  const sessionUuid = session.id.replace(/^tm_session_/, '');
  const cleanUrl = (supabaseUrl || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
  const cleanKey = (supabaseAnonKey || DEFAULT_SUPABASE_ANON_KEY).trim();
  if (!cleanUrl || !cleanKey || !sessionUuid) return false;

  const payload: Record<string, unknown> = {
    id: sessionUuid,
    venue: session.room || 'Live Poker',
    game: session.stakes || '$1/$3 NLH',
    buy_in: session.buyIn ?? 0,
    cash_out: session.cashOut ?? session.buyIn ?? 0,
    status: session.status || 'active',
    created_at: session.createdAt || new Date().toISOString(),
    ended_at: session.endedAt ?? null,
    hands_per_hour: session.handsPerHour || 30,
    manual_hands_dealt: session.manualHandsDealt ?? null
  };
  if (userId) {
    payload.user_id = userId;
  }

  try {
    const res = await fetch(`${cleanUrl}/rest/v1/sessions?on_conflict=id`, {
      method: 'POST',
      headers: {
        apikey: cleanKey,
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        Prefer: 'resolution=merge-duplicates,return=minimal'
      },
      body: JSON.stringify(payload)
    });
    return res.ok;
  } catch (err) {
    console.warn('Could not upsert live session to Supabase (saved locally in IndexedDB):', err);
    return false;
  }
}

/**
 * Insert a Mood Check-In from the Live PWA Session into Supabase (`public.check_ins`).
 */
export async function insertCheckInIntoSupabase(
  sessionId: string,
  checkIn: TableMateCheckIn,
  supabaseUrl = DEFAULT_SUPABASE_URL,
  supabaseAnonKey = DEFAULT_SUPABASE_ANON_KEY,
  accessToken?: string | null,
  userId?: string | null
): Promise<boolean> {
  if (!sessionId.startsWith('tm_session_') || !accessToken) return false;
  const sessionUuid = sessionId.replace(/^tm_session_/, '');
  const cleanUrl = (supabaseUrl || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
  const cleanKey = (supabaseAnonKey || DEFAULT_SUPABASE_ANON_KEY).trim();
  if (!cleanUrl || !cleanKey || !sessionUuid) return false;

  const payload: Record<string, unknown> = {
    id: checkIn.id,
    session_id: sessionUuid,
    number: checkIn.number,
    mental_state: checkIn.mentalState,
    answered_at: checkIn.answeredAt || new Date().toISOString(),
    scheduled_at: checkIn.scheduledAt || new Date().toISOString()
  };
  if (userId) {
    payload.user_id = userId;
  }

  try {
    const res = await fetch(`${cleanUrl}/rest/v1/check_ins?on_conflict=id`, {
      method: 'POST',
      headers: {
        apikey: cleanKey,
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        Prefer: 'resolution=merge-duplicates,return=minimal'
      },
      body: JSON.stringify(payload)
    });
    return res.ok;
  } catch {
    return false;
  }
}

/**
 * Merge newly synced Table Mate sessions & hands with local IndexedDB records.
 * Preserves local non-TableMate records AND preserves any user-enriched full hand histories,
 * study ranges, scores, analyzed flags, and extra notes/tags on previously synced Table Mate hands.
 */
export function mergeSyncedTableMateData(
  existingHands: HandRecord[],
  existingSessions: Session[],
  sync: TableMateSyncSummary
): { mergedHands: HandRecord[]; mergedSessions: Session[] } {
  const existingHandById = new Map(existingHands.map(h => [h.id, h]));

  const mergedTmHands = sync.hands.map(incoming => {
    const prev = existingHandById.get(incoming.id);
    if (!prev) return incoming;

    // If the user already enriched this quick-logged hand locally (and Supabase still only has a quick-log),
    // keep their local full replayable history rather than overwriting with the shorthand quick-log!
    // If Supabase ALSO has the full history (`incoming.needsDetails === false`), take the freshly parsed
    // incoming hand (so parser fixes auto-heal cached hands!) while preserving study ranges/notes/scores.
    if (prev.needsDetails === false && incoming.needsDetails !== false) {
      return {
        ...prev,
        sessionName: incoming.sessionName,
        room: incoming.room,
        date: incoming.date
      };
    }

    return {
      ...incoming,
      needsDetails: incoming.needsDetails === false ? false : prev.needsDetails === false ? false : incoming.needsDetails,
      analyzed: prev.analyzed || incoming.analyzed,
      score: prev.score ?? incoming.score,
      villainRanges: prev.villainRanges || incoming.villainRanges,
      tags: Array.from(new Set([...incoming.tags, ...(prev.tags || [])])),
      notes: prev.notes && prev.notes.length > incoming.notes.length ? prev.notes : incoming.notes,
      players: incoming.players.map(p => {
        const oldP = prev.players.find(op => op.position === p.position);
        return oldP
          ? { ...p, avatarSeed: oldP.avatarSeed || p.avatarSeed, archetype: oldP.archetype || p.archetype }
          : p;
      })
    };
  });

  const nonTmHands = existingHands.filter(h => !h.id.startsWith('tm_'));
  const mergedHands = [...mergedTmHands, ...nonTmHands].sort(
    (a, b) => new Date(b.date).getTime() - new Date(a.date).getTime()
  );

  const nonTmSessions = existingSessions.filter(s => !s.id.startsWith('tm_session_') && s.source !== 'tablemate');
  const mergedSessions = [...sync.sessions, ...nonTmSessions].sort(
    (a, b) => new Date(b.createdAt || b.date).getTime() - new Date(a.createdAt || a.date).getTime()
  );

  return { mergedHands, mergedSessions };
}

function escapeCSV(val: unknown): string {
  const s = String(val ?? '');
  if (/[",\n\r]/.test(s)) {
    return `"${s.replace(/"/g, '""')}"`;
  }
  return s;
}

function triggerCSVDownload(filename: string, csvContent: string) {
  const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
}

export function downloadSessionsCSV(sessions: Session[]) {
  const headers = [
    'Date',
    'Start Time',
    'End Time',
    'Duration (min)',
    'Venue',
    'Stakes',
    'Buy-In ($)',
    'Cash-Out ($)',
    'Net Profit ($)',
    'Hourly ($/hr)',
    'Logged Hands',
    'VPIP Hands',
    'PFR Hands',
    'Won',
    'Whiffed ($0 Postflop)',
    'Postflop Lost',
    'Status'
  ];

  const fmtTime = (iso?: string | null) => {
    if (!iso) return '';
    const d = new Date(iso);
    return Number.isNaN(d.getTime())
      ? ''
      : d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  };

  const rows = sessions.map(s => {
    const hrs = (s.durationMinutes || 0) / 60;
    const hourly = hrs >= 0.08 ? Math.round((s.netResultUSD / hrs) * 100) / 100 : '';
    return [
      s.date,
      fmtTime(s.createdAt),
      fmtTime(s.endedAt),
      s.durationMinutes ?? '',
      s.room,
      s.stakes,
      s.buyIn ?? '',
      s.cashOut ?? '',
      s.netResultUSD,
      hourly,
      s.handCount,
      s.vpipHandsCount ?? '',
      s.pfrHandsCount ?? '',
      s.wonHandsCount ?? '',
      s.whiffedHandsCount ?? '',
      s.lostHandsCount ?? '',
      s.status ?? ''
    ]
      .map(escapeCSV)
      .join(',');
  });

  const csv = [headers.join(','), ...rows].join('\n');
  triggerCSVDownload(`tablemate_sessions_${new Date().toISOString().split('T')[0]}.csv`, csv);
}

export function downloadHandsCSV(hands: HandRecord[]) {
  const headers = [
    'Date',
    'Session',
    'Venue',
    'Stakes',
    'Position',
    'Hero Cards',
    'Pot Type',
    'VPIP',
    'PFR',
    '3-Bet',
    'Outcome',
    'Net ($)',
    'Net (BB)',
    'Tags',
    'Notes'
  ];

  const rows = hands.map(h => {
    const cards = h.heroCards ? `${h.heroCards[0].rank}${h.heroCards[0].suit} ${h.heroCards[1].rank}${h.heroCards[1].suit}` : '';
    const isWhiffed = h.tags?.includes('Whiffed');
    const outcome = h.won ? 'Won' : isWhiffed ? 'Whiffed (Loss)' : 'Lost';
    return [
      h.date,
      h.sessionName,
      h.room,
      h.stakes,
      h.heroPosition,
      cards,
      h.potType,
      h.vpip ? 'TRUE' : 'FALSE',
      h.pfr ? 'TRUE' : 'FALSE',
      h.threeBet ? 'TRUE' : 'FALSE',
      outcome,
      h.netResult,
      h.netResultBB,
      (h.tags || []).join(' | '),
      (h.notes || '').replace(/\n/g, ' ')
    ]
      .map(escapeCSV)
      .join(',');
  });

  const csv = [headers.join(','), ...rows].join('\n');
  triggerCSVDownload(`tablemate_hands_${new Date().toISOString().split('T')[0]}.csv`, csv);
}
