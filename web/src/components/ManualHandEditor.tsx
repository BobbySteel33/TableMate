import React, { useState, useEffect, useMemo } from 'react';
import {
  ActionType,
  Card,
  HandAction,
  HandRecord,
  Player,
  PlayerArchetype,
  Position,
  PotType,
  Street
} from '../types/poker';
import { parseCardsList } from '../utils/handParser';
import { getPlayerColor } from '../utils/playerColors';
import { CardView } from './CardView';
import {
  Users,
  Layers,
  ChevronDown,
  ChevronUp,
  Plus,
  Trash2
} from 'lucide-react';

const ARCHETYPES: PlayerArchetype[] = [
  'STANDARD REC',
  'TAG',
  'LAG',
  'FISH',
  'CALLING STATION',
  'MANIAC',
  'NIT'
];

const ACTION_TYPES: { value: ActionType; label: string }[] = [
  { value: 'post_sb', label: 'Post SB' },
  { value: 'post_bb', label: 'Post BB' },
  { value: 'fold', label: 'Fold' },
  { value: 'check', label: 'Check' },
  { value: 'call', label: 'Call' },
  { value: 'bet', label: 'Bet' },
  { value: 'raise', label: 'Raise to' },
  { value: 'all-in', label: 'All-In' },
  { value: 'showdown', label: 'Showdown' }
];

const POT_TYPES: PotType[] = ['LIMPED', 'SRP', '3BP', '4BP'];

interface EditablePlayerRow {
  id: string;
  seatNumber: number;
  position: Position;
  name: string;
  chipStack: number;
  archetype: PlayerArchetype;
  isHero: boolean;
  avatarSeed?: string;
  cardsText: string;
}

interface EditableActionRow {
  id: string;
  street: Street;
  playerSeat: number;
  actionType: ActionType;
  amount: number;
  isAllIn: boolean;
}

interface ManualHandEditorProps {
  hand: HandRecord;
  fourColorDeck: boolean;
  onDraftChange: (updatedHand: HandRecord, canonicalText: string, validationError: string | null) => void;
}

function cardsToInputText(cards?: Card[] | null): string {
  if (!cards || cards.length === 0) return '';
  return cards.map(c => `${c.rank}${c.suit}`).join(' ');
}

function suitEmoji(suit: string): string {
  return suit === 's' ? '♠' : suit === 'h' ? '♥' : suit === 'd' ? '♦' : '♣';
}

function formatCardsPretty(cards: Card[]): string {
  return cards.map(c => `${c.rank}${suitEmoji(c.suit)}`).join(' ');
}

function recomputeActionsPotAndDescriptions(
  rawRows: EditableActionRow[],
  players: Player[],
  bb: number
): { actions: HandAction[]; finalPot: number } {
  const playerBySeat = new Map<number, Player>();
  players.forEach(p => playerBySeat.set(p.seatNumber, p));

  let runningPot = 0;
  let currentStreet: Street = 'preflop';
  let streetWagers: Record<number, number> = {};
  const result: HandAction[] = [];

  for (const row of rawRows) {
    const p = playerBySeat.get(row.playerSeat) || players[0];
    if (!p) continue;

    if (row.street !== currentStreet) {
      currentStreet = row.street;
      streetWagers = {};
    }

    const amt = Math.max(0, Number(row.amount) || 0);
    const prevWager = streetWagers[p.seatNumber] || 0;
    let incremental = 0;

    if (
      row.actionType === 'post_sb' ||
      row.actionType === 'post_bb' ||
      row.actionType === 'post_straddle'
    ) {
      incremental = amt;
      streetWagers[p.seatNumber] = amt;
    } else if (
      row.actionType === 'call' ||
      row.actionType === 'bet' ||
      row.actionType === 'raise' ||
      row.actionType === 'all-in'
    ) {
      incremental = Math.max(0, amt - prevWager);
      streetWagers[p.seatNumber] = Math.max(prevWager, amt);
    }

    runningPot = Math.round((runningPot + incremental) * 100) / 100;
    const actor = p.isHero ? 'Hero' : p.position;

    let desc = `${actor} ${row.actionType}`;
    if (row.actionType === 'post_sb') desc = `${actor} posts SB $${amt}`;
    else if (row.actionType === 'post_bb') desc = `${actor} posts BB $${amt}`;
    else if (row.actionType === 'fold') desc = `${actor} folds`;
    else if (row.actionType === 'check') desc = `${actor} checks`;
    else if (row.actionType === 'call') desc = amt > 0 ? `${actor} calls $${amt}` : `${actor} calls`;
    else if (row.actionType === 'bet') desc = `${actor} bets $${amt}`;
    else if (row.actionType === 'raise') desc = `${actor} raises to $${amt}`;
    else if (row.actionType === 'all-in') desc = `${actor} all-in $${amt}`;
    else if (row.actionType === 'showdown') {
      desc = p.cards
        ? `${actor} shows [${p.cards[0].rank}${p.cards[0].suit} ${p.cards[1].rank}${p.cards[1].suit}]`
        : `${actor} shows cards`;
    }

    result.push({
      id: row.id,
      street: row.street,
      playerSeat: p.seatNumber,
      playerPosition: p.position,
      playerName: p.name,
      actionType: row.actionType,
      amount: amt,
      amountBB: Math.round((amt / bb) * 10) / 10,
      potAfter: runningPot,
      potAfterBB: Math.round((runningPot / bb) * 10) / 10,
      isHero: p.isHero,
      isAllIn: row.isAllIn || row.actionType === 'all-in',
      description: desc
    });
  }

  return { actions: result, finalPot: runningPot };
}

/**
 * Serialize a manually edited HandRecord into a clean Live Cash hand history string
 * so Supabase cloud sync stores all edited opponent stack depths, cards, and actions.
 */
export function serializeHandToLiveCashText(h: HandRecord): string {
  const lines: string[] = [];
  lines.push(`${h.stakes} ${h.tableSize} – Live Cash`);
  const heroPlayer = h.players.find(p => p.isHero);
  const heroStack = Math.round(heroPlayer?.chipStack || h.effectiveStack);
  lines.push(`${h.heroPosition} / ${formatCardsPretty(h.heroCards)} / $${heroStack}`);

  const villains = h.players.filter(p => !p.isHero);
  if (villains.length > 0) {
    lines.push('Villains:');
    villains.forEach(v => {
      const archNote = v.archetype && v.archetype !== 'STANDARD REC' ? ` (${v.archetype})` : '';
      lines.push(`${v.position} – $${Math.round(v.chipStack)} Effective${archNote}`);
    });
  }

  const realActs = h.actions.filter(
    a => a.playerName !== 'Dealer' && a.actionType !== 'post_sb' && a.actionType !== 'post_bb' && a.actionType !== 'showdown'
  );
  const byStreet = (st: Street) => realActs.filter(a => a.street === st).map(a => a.description).join(' / ');

  const pf = byStreet('preflop');
  if (pf) {
    lines.push('Preflop:');
    lines.push(pf);
  }
  if (h.flop) {
    lines.push(`Flop – ${formatCardsPretty(h.flop)}`);
    const fl = byStreet('flop');
    if (fl) lines.push(fl);
  }
  if (h.turn) {
    lines.push(`Turn – ${formatCardsPretty([h.turn])}`);
    const tn = byStreet('turn');
    if (tn) lines.push(tn);
  }
  if (h.river) {
    lines.push(`River – ${formatCardsPretty([h.river])}`);
    const rv = byStreet('river');
    if (rv) lines.push(rv);
  }

  lines.push(`Total Pot: $${Math.round(h.totalPot)}`);

  const resultBits: string[] = [];
  for (const [k, cards] of Object.entries(h.showdownCards || {})) {
    if (k.toLowerCase() === 'hero') continue;
    resultBits.push(`${k} shows ${formatCardsPretty(cards)}`);
  }
  resultBits.push(
    h.netResult >= 0
      ? `Hero wins +$${Math.round(h.netResult)}`
      : `Hero loses -$${Math.abs(Math.round(h.netResult))}`
  );
  lines.push(`Result: ${resultBits.join('; ')}.`);

  return lines.join('\n');
}

export const ManualHandEditor: React.FC<ManualHandEditorProps> = ({
  hand,
  fourColorDeck,
  onDraftChange
}) => {
  const [room, setRoom] = useState(hand.room || 'Live Cash');
  const [smallBlind, setSmallBlind] = useState(String(hand.smallBlind || 1));
  const [bigBlind, setBigBlind] = useState(String(hand.bigBlind || 2));
  const [potType, setPotType] = useState<PotType>(hand.potType || 'SRP');
  const [netResultStr, setNetResultStr] = useState(String(Math.round(hand.netResult || 0)));
  const [effectiveStackStr, setEffectiveStackStr] = useState(String(Math.round(hand.effectiveStack || 200)));
  const [effStackTouched, setEffStackTouched] = useState(false);

  const [heroSeat, setHeroSeat] = useState<number>(hand.heroSeat);
  const [heroCardsText, setHeroCardsText] = useState(cardsToInputText(hand.heroCards));
  const [boardCardsText, setBoardCardsText] = useState(cardsToInputText(hand.board));
  const [notes, setNotes] = useState(hand.notes || '');

  const [bulkVillainStack, setBulkVillainStack] = useState('');
  const [showActionsSection, setShowActionsSection] = useState(false);

  const [playerRows, setPlayerRows] = useState<EditablePlayerRow[]>(() =>
    hand.players.map(p => {
      const sdCards =
        !p.isHero
          ? p.cards || hand.showdownCards?.[p.name] || hand.showdownCards?.[p.position]
          : undefined;
      return {
        id: p.id,
        seatNumber: p.seatNumber,
        position: p.position,
        name: p.isHero ? 'Hero' : p.name,
        chipStack: Math.round(p.chipStack || hand.effectiveStack || 200),
        archetype: p.archetype || 'STANDARD REC',
        isHero: p.isHero,
        avatarSeed: p.avatarSeed,
        cardsText: cardsToInputText(sdCards)
      };
    })
  );

  const [actionRows, setActionRows] = useState<EditableActionRow[]>(() =>
    hand.actions
      .filter(a => a.playerName !== 'Dealer')
      .map(a => ({
        id: a.id,
        street: a.street,
        playerSeat: a.playerSeat,
        actionType: a.actionType,
        amount: a.amount,
        isAllIn: Boolean(a.isAllIn)
      }))
  );

  // Reset form if a different hand is opened
  useEffect(() => {
    setRoom(hand.room || 'Live Cash');
    setSmallBlind(String(hand.smallBlind || 1));
    setBigBlind(String(hand.bigBlind || 2));
    setPotType(hand.potType || 'SRP');
    setNetResultStr(String(Math.round(hand.netResult || 0)));
    setEffectiveStackStr(String(Math.round(hand.effectiveStack || 200)));
    setEffStackTouched(false);
    setHeroSeat(hand.heroSeat);
    setHeroCardsText(cardsToInputText(hand.heroCards));
    setBoardCardsText(cardsToInputText(hand.board));
    setNotes(hand.notes || '');
    setPlayerRows(
      hand.players.map(p => {
        const sdCards =
          !p.isHero
            ? p.cards || hand.showdownCards?.[p.name] || hand.showdownCards?.[p.position]
            : undefined;
        return {
          id: p.id,
          seatNumber: p.seatNumber,
          position: p.position,
          name: p.isHero ? 'Hero' : p.name,
          chipStack: Math.round(p.chipStack || hand.effectiveStack || 200),
          archetype: p.archetype || 'STANDARD REC',
          isHero: p.isHero,
          avatarSeed: p.avatarSeed,
          cardsText: cardsToInputText(sdCards)
        };
      })
    );
    setActionRows(
      hand.actions
        .filter(a => a.playerName !== 'Dealer')
        .map(a => ({
          id: a.id,
          street: a.street,
          playerSeat: a.playerSeat,
          actionType: a.actionType,
          amount: a.amount,
          isAllIn: Boolean(a.isAllIn)
        }))
    );
  }, [hand.id]);

  // Parsed live cards for previews & validation
  const parsedHeroCards = useMemo(() => parseCardsList(heroCardsText), [heroCardsText]);
  const parsedBoardCards = useMemo(() => parseCardsList(boardCardsText), [boardCardsText]);

  // Build updated HandRecord on every change and push up to parent modal
  useEffect(() => {
    const sb = Math.max(0.5, parseFloat(smallBlind) || hand.smallBlind || 1);
    const bb = Math.max(1, parseFloat(bigBlind) || hand.bigBlind || 2);
    const stakesStr = `$${sb}/$${bb}`;

    let validationError: string | null = null;
    if (parsedHeroCards.length < 2) {
      validationError = 'Enter 2 valid Hero cards (e.g. "As Qh" or "9h 9d").';
    } else if (
      parsedBoardCards.length !== 0 &&
      parsedBoardCards.length !== 3 &&
      parsedBoardCards.length !== 4 &&
      parsedBoardCards.length !== 5
    ) {
      validationError = 'Board must have 0 (preflop), 3 (flop), 4 (turn), or 5 (river) cards.';
    }

    const finalHeroCards: [Card, Card] =
      parsedHeroCards.length >= 2
        ? [parsedHeroCards[0], parsedHeroCards[1]]
        : hand.heroCards;

    const finalBoard: Card[] =
      parsedBoardCards.length === 0 ||
      parsedBoardCards.length === 3 ||
      parsedBoardCards.length === 4 ||
      parsedBoardCards.length === 5
        ? parsedBoardCards
        : hand.board;

    const flop: [Card, Card, Card] | null =
      finalBoard.length >= 3 ? [finalBoard[0], finalBoard[1], finalBoard[2]] : null;
    const turn: Card | null = finalBoard.length >= 4 ? finalBoard[3] : null;
    const river: Card | null = finalBoard.length >= 5 ? finalBoard[4] : null;

    const showdownCards: Record<string, [Card, Card]> = {};
    const updatedPlayers: Player[] = playerRows.map(pr => {
      const isHero = pr.seatNumber === heroSeat;
      const cleanStack = Math.max(1, Number(pr.chipStack) || bb * 100);
      const parsedVillainCards = !isHero ? parseCardsList(pr.cardsText) : [];
      const villainPair: [Card, Card] | undefined =
        parsedVillainCards.length >= 2
          ? [parsedVillainCards[0], parsedVillainCards[1]]
          : undefined;

      const displayName = isHero ? 'Hero' : pr.name.trim() || pr.position;
      if (villainPair) {
        showdownCards[pr.position] = villainPair;
      }

      return {
        id: pr.id,
        seatNumber: pr.seatNumber,
        position: pr.position,
        name: displayName,
        chipStack: cleanStack,
        chipStackBB: Math.round((cleanStack / bb) * 10) / 10,
        isHero,
        archetype: pr.archetype,
        avatarSeed: pr.avatarSeed,
        cards: isHero ? finalHeroCards : villainPair
      };
    });

    const heroPlayer = updatedPlayers.find(p => p.isHero) || updatedPlayers[0];
    const heroPos: Position = heroPlayer?.position || hand.heroPosition;

    const { actions: recomputedActions, finalPot } = recomputeActionsPotAndDescriptions(
      actionRows,
      updatedPlayers,
      bb
    );

    // Compute effective stack automatically from Hero vs active villains unless manually overridden
    const participatingSeats = new Set(
      recomputedActions
        .filter(a => a.actionType !== 'fold' && a.actionType !== 'post_sb' && a.actionType !== 'post_bb')
        .map(a => a.playerSeat)
    );
    const activeVillainStacks = updatedPlayers
      .filter(p => !p.isHero && (participatingSeats.size === 0 || participatingSeats.has(p.seatNumber)))
      .map(p => p.chipStack);
    const heroStack = heroPlayer?.chipStack || 200;
    const autoEffStack =
      activeVillainStacks.length > 0
        ? Math.min(heroStack, Math.max(...activeVillainStacks))
        : heroStack;

    const effStackUSD = effStackTouched
      ? Math.max(1, parseFloat(effectiveStackStr) || autoEffStack)
      : autoEffStack;

    const netUSD = Number(netResultStr);
    const safeNetUSD = Number.isFinite(netUSD) ? netUSD : hand.netResult;
    const totalPotUSD = finalPot > 0 ? finalPot : hand.totalPot;

    const updatedHand: HandRecord = {
      ...hand,
      room: room.trim() || hand.room,
      stakes: stakesStr,
      smallBlind: sb,
      bigBlind: bb,
      potType,
      heroSeat: heroPlayer?.seatNumber || hand.heroSeat,
      heroPosition: heroPos,
      heroCards: finalHeroCards,
      board: finalBoard,
      flop,
      turn,
      river,
      players: updatedPlayers,
      actions: recomputedActions,
      showdownCards,
      totalPot: totalPotUSD,
      totalPotBB: Math.round((totalPotUSD / bb) * 10) / 10,
      effectiveStack: effStackUSD,
      effectiveStackBB: Math.round((effStackUSD / bb) * 10) / 10,
      netResult: safeNetUSD,
      netResultBB: Math.round((safeNetUSD / bb) * 10) / 10,
      won: safeNetUSD >= 0,
      notes,
      needsDetails: hand.needsDetails && recomputedActions.length < 2
    };

    const canonicalText = serializeHandToLiveCashText(updatedHand);
    onDraftChange(updatedHand, canonicalText, validationError);
  }, [
    room,
    smallBlind,
    bigBlind,
    potType,
    netResultStr,
    effectiveStackStr,
    effStackTouched,
    heroSeat,
    heroCardsText,
    boardCardsText,
    notes,
    playerRows,
    actionRows,
    parsedHeroCards,
    parsedBoardCards
  ]);

  const bbNum = Math.max(1, parseFloat(bigBlind) || 2);

  const handleUpdatePlayer = (seatNumber: number, patch: Partial<EditablePlayerRow>) => {
    setPlayerRows(prev =>
      prev.map(p => (p.seatNumber === seatNumber ? { ...p, ...patch } : p))
    );
  };

  const handleApplyBulkVillainStack = () => {
    const val = parseFloat(bulkVillainStack);
    if (!Number.isFinite(val) || val <= 0) return;
    setPlayerRows(prev =>
      prev.map(p => (p.seatNumber === heroSeat ? p : { ...p, chipStack: Math.round(val) }))
    );
    setBulkVillainStack('');
  };

  const handleChangeHeroSeat = (newSeat: number) => {
    setHeroSeat(newSeat);
    setPlayerRows(prev =>
      prev.map(p => ({
        ...p,
        isHero: p.seatNumber === newSeat,
        name: p.seatNumber === newSeat ? 'Hero' : p.name === 'Hero' ? p.position : p.name
      }))
    );
  };

  const handleUpdateAction = (idx: number, patch: Partial<EditableActionRow>) => {
    setActionRows(prev => prev.map((a, i) => (i === idx ? { ...a, ...patch } : a)));
  };

  const handleDeleteAction = (idx: number) => {
    setActionRows(prev => prev.filter((_, i) => i !== idx));
  };

  const handleAddAction = () => {
    const last = actionRows[actionRows.length - 1];
    setActionRows(prev => [
      ...prev,
      {
        id: `manual_act_${Date.now()}_${prev.length}`,
        street: last?.street || 'preflop',
        playerSeat: heroSeat,
        actionType: 'call',
        amount: last?.amount || bbNum,
        isAllIn: false
      }
    ]);
  };

  return (
    <div className="space-y-4 text-xs">
      {/* 1. Stakes, Room, Effective Stack & Result */}
      <div className="bg-[#151822] border border-[#242A3A] rounded-xl p-3.5 space-y-3">
        <div className="flex items-center justify-between">
          <span className="text-[10.5px] font-extrabold uppercase tracking-wider text-gray-400">
            Game, Stakes & Result
          </span>
          <div className="flex items-center space-x-1">
            {POT_TYPES.map(pt => (
              <button
                key={pt}
                type="button"
                onClick={() => setPotType(pt)}
                className={`px-2 py-0.5 rounded text-[10px] font-bold transition ${
                  potType === pt
                    ? 'bg-primary text-white'
                    : 'bg-[#0F1117] text-gray-400 hover:text-white border border-[#262C3B]'
                }`}
              >
                {pt}
              </button>
            ))}
          </div>
        </div>

        <div className="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
          <div className="col-span-2 sm:col-span-1">
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">Venue</label>
            <input
              type="text"
              value={room}
              onChange={e => setRoom(e.target.value)}
              className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs text-white focus:outline-none focus:border-primary"
            />
          </div>

          <div>
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">SB ($)</label>
            <input
              type="number"
              min="0.5"
              step="0.5"
              value={smallBlind}
              onChange={e => setSmallBlind(e.target.value)}
              className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono text-white focus:outline-none focus:border-primary"
            />
          </div>

          <div>
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">BB ($)</label>
            <input
              type="number"
              min="1"
              step="1"
              value={bigBlind}
              onChange={e => setBigBlind(e.target.value)}
              className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono text-white focus:outline-none focus:border-primary"
            />
          </div>

          <div>
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">
              Eff Stack ($)
            </label>
            <input
              type="number"
              min="1"
              step="5"
              value={effectiveStackStr}
              onChange={e => {
                setEffStackTouched(true);
                setEffectiveStackStr(e.target.value);
              }}
              className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono text-white focus:outline-none focus:border-primary"
            />
          </div>

          <div>
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">
              Hero Net ($)
            </label>
            <input
              type="number"
              step="1"
              value={netResultStr}
              onChange={e => setNetResultStr(e.target.value)}
              className={`w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono font-bold focus:outline-none focus:border-primary ${
                Number(netResultStr) >= 0 ? 'text-emerald-400' : 'text-rose-400'
              }`}
            />
          </div>
        </div>
      </div>

      {/* 2. Hero Position, Hero Cards & Community Board */}
      <div className="bg-[#151822] border border-[#242A3A] rounded-xl p-3.5 space-y-3">
        <span className="text-[10.5px] font-extrabold uppercase tracking-wider text-gray-400 block">
          Hero & Board Cards
        </span>
        <div className="grid grid-cols-1 sm:grid-cols-12 gap-3 items-start">
          <div className="sm:col-span-3">
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">Hero Seat</label>
            <select
              value={heroSeat}
              onChange={e => handleChangeHeroSeat(Number(e.target.value))}
              className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono font-bold text-primary focus:outline-none focus:border-primary"
            >
              {playerRows.map(p => (
                <option key={p.seatNumber} value={p.seatNumber}>
                  {p.position} (Seat {p.seatNumber})
                </option>
              ))}
            </select>
          </div>

          <div className="sm:col-span-4">
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">
              Hero Cards (e.g. As Qh)
            </label>
            <div className="flex items-center space-x-2">
              <input
                type="text"
                value={heroCardsText}
                onChange={e => setHeroCardsText(e.target.value)}
                placeholder="As Qh"
                className="flex-1 min-w-0 bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono text-white focus:outline-none focus:border-primary"
              />
              {parsedHeroCards.length >= 2 && (
                <div className="flex space-x-1 shrink-0">
                  <CardView card={parsedHeroCards[0]} size="xs" fourColorDeck={fourColorDeck} />
                  <CardView card={parsedHeroCards[1]} size="xs" fourColorDeck={fourColorDeck} />
                </div>
              )}
            </div>
          </div>

          <div className="sm:col-span-5">
            <label className="text-[10px] font-bold uppercase text-gray-400 block mb-1">
              Board (Flop / Turn / River)
            </label>
            <div className="flex items-center space-x-2">
              <input
                type="text"
                value={boardCardsText}
                onChange={e => setBoardCardsText(e.target.value)}
                placeholder="Ah Qs 7c 2d 9s (or blank)"
                className="flex-1 min-w-0 bg-[#0E1016] border border-[#282F40] rounded-lg px-2.5 py-1.5 text-xs font-mono text-white focus:outline-none focus:border-primary"
              />
              {parsedBoardCards.length >= 3 && (
                <div className="flex space-x-0.5 shrink-0">
                  {parsedBoardCards.slice(0, 5).map((c, idx) => (
                    <CardView key={idx} card={c} size="xs" fourColorDeck={fourColorDeck} />
                  ))}
                </div>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* 3. Player Seats & Stack Depths */}
      <div className="bg-[#151822] border border-[#242A3A] rounded-xl p-3.5 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center space-x-1.5">
            <Users className="w-3.5 h-3.5 text-primary" />
            <span className="text-[10.5px] font-extrabold uppercase tracking-wider text-white">
              Player Stack Depths & Seats ({playerRows.length}-max)
            </span>
          </div>

          {/* Quick Bulk Stack Setter */}
          <div className="flex items-center space-x-1.5">
            <input
              type="number"
              min="1"
              step="10"
              value={bulkVillainStack}
              onChange={e => setBulkVillainStack(e.target.value)}
              placeholder="Set all villains ($)"
              className="w-32 bg-[#0E1016] border border-[#282F40] rounded-lg px-2 py-1 text-[11px] font-mono text-white placeholder-gray-500 focus:outline-none focus:border-primary"
            />
            <button
              type="button"
              onClick={handleApplyBulkVillainStack}
              disabled={!bulkVillainStack}
              className="px-2.5 py-1 rounded-lg bg-[#22293A] hover:bg-primary text-gray-200 hover:text-white text-[10.5px] font-bold disabled:opacity-40 transition"
            >
              Apply
            </button>
          </div>
        </div>

        <div className="space-y-1.5">
          {/* Column labels */}
          <div className="grid grid-cols-12 gap-2 px-2 text-[9.5px] font-bold uppercase tracking-wider text-gray-500">
            <div className="col-span-2">Seat</div>
            <div className="col-span-3">Starting Stack ($)</div>
            <div className="col-span-2">Name</div>
            <div className="col-span-3">Archetype</div>
            <div className="col-span-2">Showdown</div>
          </div>

          {playerRows.map((pr, idx) => {
            const isHero = pr.seatNumber === heroSeat;
            const seatColor = getPlayerColor(
              { ...pr, chipStackBB: pr.chipStack / bbNum, isHero },
              idx
            );
            const stackBB = Math.round((pr.chipStack / bbNum) * 10) / 10;

            return (
              <div
                key={pr.id}
                className={`grid grid-cols-12 gap-2 items-center px-2 py-1.5 rounded-lg border ${
                  isHero
                    ? 'bg-emerald-950/20 border-emerald-500/40'
                    : 'bg-[#10131B] border-[#1F2433]'
                }`}
              >
                {/* Position badge */}
                <div className="col-span-2 flex items-center space-x-1.5">
                  <span
                    style={{
                      backgroundColor: `${seatColor}22`,
                      color: seatColor,
                      borderColor: `${seatColor}55`
                    }}
                    className="px-1.5 py-0.5 rounded border text-[10px] font-black font-mono uppercase"
                  >
                    {pr.position}
                  </span>
                  {isHero && (
                    <span className="text-[9.5px] font-extrabold text-emerald-400">YOU</span>
                  )}
                </div>

                {/* Stack ($) + live BB */}
                <div className="col-span-3 flex items-center space-x-1.5">
                  <div className="relative flex-1">
                    <span className="absolute left-2 top-1.5 text-[11px] font-mono text-gray-500">$</span>
                    <input
                      type="number"
                      min="1"
                      step="5"
                      value={pr.chipStack}
                      onChange={e => {
                        const nextVal = Math.max(0, Number(e.target.value) || 0);
                        handleUpdatePlayer(pr.seatNumber, { chipStack: nextVal });
                      }}
                      className="w-full bg-[#0B0D12] border border-[#282F40] rounded-md pl-5 pr-2 py-1 text-xs font-mono font-bold text-emerald-400 focus:outline-none focus:border-primary"
                    />
                  </div>
                  <span className="text-[10px] font-mono text-gray-400 w-12 text-right shrink-0">
                    {stackBB} BB
                  </span>
                </div>

                {/* Custom Name */}
                <div className="col-span-2">
                  <input
                    type="text"
                    disabled={isHero}
                    value={isHero ? 'Hero' : pr.name}
                    onChange={e => handleUpdatePlayer(pr.seatNumber, { name: e.target.value })}
                    placeholder={pr.position}
                    className="w-full bg-[#0B0D12] border border-[#282F40] disabled:opacity-50 rounded-md px-2 py-1 text-[11px] text-gray-200 focus:outline-none focus:border-primary"
                  />
                </div>

                {/* Archetype */}
                <div className="col-span-3">
                  <select
                    disabled={isHero}
                    value={pr.archetype}
                    onChange={e =>
                      handleUpdatePlayer(pr.seatNumber, {
                        archetype: e.target.value as PlayerArchetype
                      })
                    }
                    className="w-full bg-[#0B0D12] border border-[#282F40] disabled:opacity-40 rounded-md px-1.5 py-1 text-[10.5px] text-gray-200 focus:outline-none focus:border-primary"
                  >
                    {ARCHETYPES.map(a => (
                      <option key={a} value={a}>
                        {a}
                      </option>
                    ))}
                  </select>
                </div>

                {/* Villain Showdown Cards */}
                <div className="col-span-2">
                  <input
                    type="text"
                    disabled={isHero}
                    value={isHero ? '' : pr.cardsText}
                    onChange={e => handleUpdatePlayer(pr.seatNumber, { cardsText: e.target.value })}
                    placeholder={isHero ? '—' : 'e.g. Kd Jd'}
                    className="w-full bg-[#0B0D12] border border-[#282F40] disabled:opacity-30 rounded-md px-2 py-1 text-[11px] font-mono text-amber-300 placeholder-gray-600 focus:outline-none focus:border-primary"
                  />
                </div>
              </div>
            );
          })}
        </div>
      </div>

      {/* 4. Collapsible Action Timeline Tweaker */}
      <div className="bg-[#151822] border border-[#242A3A] rounded-xl overflow-hidden">
        <button
          type="button"
          onClick={() => setShowActionsSection(prev => !prev)}
          className="w-full flex items-center justify-between px-3.5 py-2.5 hover:bg-[#1A1F2D] transition"
        >
          <div className="flex items-center space-x-2">
            <Layers className="w-3.5 h-3.5 text-indigo-400" />
            <span className="text-[10.5px] font-extrabold uppercase tracking-wider text-white">
              Edit Street Actions ({actionRows.length})
            </span>
            <span className="text-[10px] text-gray-400">
              Adjust bet sizes, fix a misparsed action, or add/remove steps
            </span>
          </div>
          {showActionsSection ? (
            <ChevronUp className="w-4 h-4 text-gray-400" />
          ) : (
            <ChevronDown className="w-4 h-4 text-gray-400" />
          )}
        </button>

        {showActionsSection && (
          <div className="px-3.5 pb-3.5 pt-1 border-t border-[#222838] space-y-1.5">
            {actionRows.map((act, idx) => (
              <div
                key={act.id}
                className="grid grid-cols-12 gap-1.5 items-center bg-[#0F121A] border border-[#1E2332] rounded-lg px-2 py-1"
              >
                <select
                  value={act.street}
                  onChange={e => handleUpdateAction(idx, { street: e.target.value as Street })}
                  className="col-span-2 bg-[#161A25] border border-[#262D3F] rounded px-1.5 py-1 text-[10.5px] uppercase font-mono text-gray-300"
                >
                  <option value="preflop">Preflop</option>
                  <option value="flop">Flop</option>
                  <option value="turn">Turn</option>
                  <option value="river">River</option>
                </select>

                <select
                  value={act.playerSeat}
                  onChange={e => handleUpdateAction(idx, { playerSeat: Number(e.target.value) })}
                  className="col-span-3 bg-[#161A25] border border-[#262D3F] rounded px-1.5 py-1 text-[10.5px] font-mono font-bold text-white"
                >
                  {playerRows.map(p => (
                    <option key={p.seatNumber} value={p.seatNumber}>
                      {p.position} {p.seatNumber === heroSeat ? '(Hero)' : ''}
                    </option>
                  ))}
                </select>

                <select
                  value={act.actionType}
                  onChange={e =>
                    handleUpdateAction(idx, { actionType: e.target.value as ActionType })
                  }
                  className="col-span-3 bg-[#161A25] border border-[#262D3F] rounded px-1.5 py-1 text-[10.5px] text-gray-200"
                >
                  {ACTION_TYPES.map(t => (
                    <option key={t.value} value={t.value}>
                      {t.label}
                    </option>
                  ))}
                </select>

                <div className="col-span-3 relative">
                  <span className="absolute left-2 top-1 text-[10.5px] font-mono text-gray-500">$</span>
                  <input
                    type="number"
                    min="0"
                    step="1"
                    disabled={act.actionType === 'fold' || act.actionType === 'check' || act.actionType === 'showdown'}
                    value={act.actionType === 'fold' || act.actionType === 'check' || act.actionType === 'showdown' ? 0 : act.amount}
                    onChange={e =>
                      handleUpdateAction(idx, { amount: Math.max(0, Number(e.target.value) || 0) })
                    }
                    className="w-full bg-[#161A25] border border-[#262D3F] disabled:opacity-35 rounded pl-5 pr-1.5 py-1 text-[10.5px] font-mono text-white"
                  />
                </div>

                <div className="col-span-1 flex justify-end">
                  <button
                    type="button"
                    onClick={() => handleDeleteAction(idx)}
                    title="Remove action"
                    className="p-1 text-gray-500 hover:text-rose-400 rounded transition"
                  >
                    <Trash2 className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>
            ))}

            <button
              type="button"
              onClick={handleAddAction}
              className="mt-1 inline-flex items-center space-x-1 px-2.5 py-1 rounded-lg bg-[#1D2333] hover:bg-primary/20 border border-[#2C3449] hover:border-primary/40 text-[11px] font-bold text-gray-300 hover:text-primary transition"
            >
              <Plus className="w-3.5 h-3.5" />
              <span>Add Action</span>
            </button>
          </div>
        )}
      </div>

      {/* 5. Notes */}
      <div className="bg-[#151822] border border-[#242A3A] rounded-xl p-3.5 space-y-1.5">
        <label className="text-[10.5px] font-extrabold uppercase tracking-wider text-gray-400 block">
          Hand Notes
        </label>
        <textarea
          rows={2}
          value={notes}
          onChange={e => setNotes(e.target.value)}
          placeholder="Add or edit study notes for this hand..."
          className="w-full bg-[#0E1016] border border-[#282F40] rounded-lg p-2.5 text-xs text-white placeholder-gray-600 focus:outline-none focus:border-primary resize-y"
        />
      </div>
    </div>
  );
};
