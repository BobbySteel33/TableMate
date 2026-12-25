import { Card, Street } from '../types/poker';
import {
  evaluateHand,
  getFullDeck,
  areCardsEqual,
  cardToString
} from './pokerEvaluator';
import {
  HAND_MAP,
  isComboBlocked,
  stringToCombo,
  GLOBAL_MATRIX
} from './rangeMatrixUtils';

export interface EquityResult {
  heroEquity: number; // e.g. 90.9
  villainEquity: number;
  tieEquity: number;
  runoutsCount: number;
  heroWins: number;
  villainWins: number;
  ties: number;
}

export interface PlayerEquitySpec {
  id: string;
  isHero: boolean;
  cards?: [Card, Card];
  rangeWeights?: Record<string, number>; // combo name -> weight (0-100)
}

// Check if a card is in list of cards
function containsCard(list: Card[], card: Card): boolean {
  return list.some(c => areCardsEqual(c, card));
}

// Get undealt remaining cards in deck
export function getRemainingDeck(deadCards: Card[]): Card[] {
  const fullDeck = getFullDeck();
  return fullDeck.filter(c => !containsCard(deadCards, c));
}

// Expand range weights into an array of concrete alive 2-card combos with weights
export function getAliveWeightedCombos(
  rangeWeights: Record<string, number>,
  deadCards: Card[]
): { combo: [Card, Card]; weight: number }[] {
  const result: { combo: [Card, Card]; weight: number }[] = [];

  for (const [handName, weight] of Object.entries(rangeWeights)) {
    if (!weight || weight <= 0) continue;
    const handInfo = HAND_MAP[handName];
    if (!handInfo) continue;

    for (const combo of handInfo.combos) {
      if (!isComboBlocked(combo, deadCards)) {
        result.push({ combo, weight });
      }
    }
  }

  return result;
}

/**
 * Fast Equity Calculation:
 * - River (5 board cards): Exact comparison across all alive villain combos.
 * - Turn (4 board cards): Exact enumeration across 44 remaining river cards * alive villain combos.
 * - Flop (3 board cards): Exact or sample simulation (up to 2,000 runouts).
 * - Preflop (0 board cards): Fast Monte Carlo simulation (up to 2,500 runouts).
 */
export function calculateEquity(
  heroCards: [Card, Card],
  board: Card[],
  villainSpec: {
    exactCards?: [Card, Card];
    rangeWeights?: Record<string, number>;
    comboWeights?: Record<string, number>;
  },
  maxIterations = 2000
): EquityResult {
  const deadCards: Card[] = [...heroCards, ...board];
  if (villainSpec.exactCards) {
    deadCards.push(...villainSpec.exactCards);
  }

  // If villain has exact showdown cards
  if (villainSpec.exactCards) {
    return calculateHeadToHeadEquity(heroCards, villainSpec.exactCards, board, maxIterations);
  }

  // Villain is defined by exact per-combo weights (post-flop narrowed) or 13x13 matrix weights
  let aliveCombos: { combo: [Card, Card]; weight: number }[] = [];
  if (villainSpec.comboWeights && Object.keys(villainSpec.comboWeights).length > 0) {
    for (const [comboStr, weight] of Object.entries(villainSpec.comboWeights)) {
      if (!weight || weight <= 0) continue;
      const combo = stringToCombo(comboStr);
      if (!isComboBlocked(combo, deadCards)) {
        aliveCombos.push({ combo, weight });
      }
    }
  } else {
    aliveCombos = getAliveWeightedCombos(villainSpec.rangeWeights || {}, deadCards);
  }
  if (aliveCombos.length === 0) {
    return {
      heroEquity: 100,
      villainEquity: 0,
      tieEquity: 0,
      runoutsCount: 1,
      heroWins: 1,
      villainWins: 0,
      ties: 0
    };
  }

  const remainingDeck = getRemainingDeck(deadCards);
  const streetLength = board.length;

  let totalHeroWinsWeight = 0;
  let totalVillainWinsWeight = 0;
  let totalTiesWeight = 0;
  let totalWeight = 0;
  let runoutsCount = 0;

  if (streetLength === 5) {
    // RIVER: 0 cards left to deal. Exact evaluation against every alive villain combo!
    const heroEval = evaluateHand([...heroCards, ...board]);

    for (const { combo, weight } of aliveCombos) {
      const villainEval = evaluateHand([...combo, ...board]);
      totalWeight += weight;
      runoutsCount++;

      if (heroEval.score > villainEval.score) {
        totalHeroWinsWeight += weight;
      } else if (heroEval.score < villainEval.score) {
        totalVillainWinsWeight += weight;
      } else {
        totalTiesWeight += weight;
      }
    }
  } else if (streetLength === 4) {
    // TURN: 1 river card to deal (44 river cards).
    // Exact enumeration: 44 cards * aliveCombos
    for (const riverCard of remainingDeck) {
      const curBoard = [...board, riverCard];
      const heroEval = evaluateHand([...heroCards, ...curBoard]);

      for (const { combo, weight } of aliveCombos) {
        // Check if villain combo conflicts with riverCard
        if (areCardsEqual(combo[0], riverCard) || areCardsEqual(combo[1], riverCard)) {
          continue;
        }

        const villainEval = evaluateHand([...combo, ...curBoard]);
        totalWeight += weight;
        runoutsCount++;

        if (heroEval.score > villainEval.score) {
          totalHeroWinsWeight += weight;
        } else if (heroEval.score < villainEval.score) {
          totalVillainWinsWeight += weight;
        } else {
          totalTiesWeight += weight;
        }
      }
    }
  } else if (streetLength === 3) {
    // FLOP: 2 cards to deal. Run fast Monte Carlo sampling across runouts & combos
    const targetSamples = Math.min(maxIterations, 1500);
    const nDeck = remainingDeck.length;

    for (let i = 0; i < targetSamples; i++) {
      // Pick random villain combo proportional to weights
      const randomComboIdx = Math.floor(Math.random() * aliveCombos.length);
      const { combo, weight } = aliveCombos[randomComboIdx];

      // Draw 2 unique random cards from deck not conflicting with villain combo
      let c1: Card, c2: Card;
      do {
        const i1 = Math.floor(Math.random() * nDeck);
        let i2 = Math.floor(Math.random() * (nDeck - 1));
        if (i2 >= i1) i2++;
        c1 = remainingDeck[i1];
        c2 = remainingDeck[i2];
      } while (
        areCardsEqual(c1, combo[0]) ||
        areCardsEqual(c1, combo[1]) ||
        areCardsEqual(c2, combo[0]) ||
        areCardsEqual(c2, combo[1])
      );

      const runoutBoard = [...board, c1, c2];
      const heroEval = evaluateHand([...heroCards, ...runoutBoard]);
      const villainEval = evaluateHand([...combo, ...runoutBoard]);

      totalWeight += weight;
      runoutsCount++;

      if (heroEval.score > villainEval.score) {
        totalHeroWinsWeight += weight;
      } else if (heroEval.score < villainEval.score) {
        totalVillainWinsWeight += weight;
      } else {
        totalTiesWeight += weight;
      }
    }
  } else {
    // PREFLOP: 5 board cards to deal. Fast Monte Carlo sampling
    const targetSamples = Math.min(maxIterations, 1800);
    const nDeck = remainingDeck.length;

    for (let i = 0; i < targetSamples; i++) {
      const randomComboIdx = Math.floor(Math.random() * aliveCombos.length);
      const { combo, weight } = aliveCombos[randomComboIdx];

      // Pick 5 distinct cards from deck
      const availableCards = remainingDeck.filter(
        c => !areCardsEqual(c, combo[0]) && !areCardsEqual(c, combo[1])
      );

      // Shuffle 5 cards
      const chosenBoard: Card[] = [];
      const availCopy = [...availableCards];
      for (let k = 0; k < 5; k++) {
        const pickIdx = Math.floor(Math.random() * availCopy.length);
        chosenBoard.push(availCopy[pickIdx]);
        availCopy.splice(pickIdx, 1);
      }

      const heroEval = evaluateHand([...heroCards, ...chosenBoard]);
      const villainEval = evaluateHand([...combo, ...chosenBoard]);

      totalWeight += weight;
      runoutsCount++;

      if (heroEval.score > villainEval.score) {
        totalHeroWinsWeight += weight;
      } else if (heroEval.score < villainEval.score) {
        totalVillainWinsWeight += weight;
      } else {
        totalTiesWeight += weight;
      }
    }
  }

  if (totalWeight === 0) {
    return {
      heroEquity: 50,
      villainEquity: 50,
      tieEquity: 0,
      runoutsCount: 0,
      heroWins: 0,
      villainWins: 0,
      ties: 0
    };
  }

  const heroEquity = Math.round(((totalHeroWinsWeight + totalTiesWeight / 2) / totalWeight) * 1000) / 10;
  const villainEquity = Math.round(((totalVillainWinsWeight + totalTiesWeight / 2) / totalWeight) * 1000) / 10;
  const tieEquity = Math.round((totalTiesWeight / totalWeight) * 1000) / 10;

  return {
    heroEquity,
    villainEquity,
    tieEquity,
    runoutsCount,
    heroWins: totalHeroWinsWeight,
    villainWins: totalVillainWinsWeight,
    ties: totalTiesWeight
  };
}

// Head-to-head exact cards equity calculation
export function calculateHeadToHeadEquity(
  heroCards: [Card, Card],
  villainCards: [Card, Card],
  board: Card[],
  maxIterations = 2000
): EquityResult {
  const deadCards = [...heroCards, ...villainCards, ...board];
  const remainingDeck = getRemainingDeck(deadCards);
  const streetLength = board.length;

  let heroWins = 0;
  let villainWins = 0;
  let ties = 0;
  let runoutsCount = 0;

  if (streetLength === 5) {
    const heroEval = evaluateHand([...heroCards, ...board]);
    const villainEval = evaluateHand([...villainCards, ...board]);
    runoutsCount = 1;
    if (heroEval.score > villainEval.score) heroWins++;
    else if (heroEval.score < villainEval.score) villainWins++;
    else ties++;
  } else if (streetLength === 4) {
    // 44 river cards
    for (const riverCard of remainingDeck) {
      const curBoard = [...board, riverCard];
      const heroEval = evaluateHand([...heroCards, ...curBoard]);
      const villainEval = evaluateHand([...villainCards, ...curBoard]);
      runoutsCount++;
      if (heroEval.score > villainEval.score) heroWins++;
      else if (heroEval.score < villainEval.score) villainWins++;
      else ties++;
    }
  } else if (streetLength === 3) {
    // Flop: 45 * 44 / 2 = 990 total turn+river combinations. We can do exact enumeration easily!
    const n = remainingDeck.length;
    for (let i = 0; i < n; i++) {
      for (let j = i + 1; j < n; j++) {
        const curBoard = [...board, remainingDeck[i], remainingDeck[j]];
        const heroEval = evaluateHand([...heroCards, ...curBoard]);
        const villainEval = evaluateHand([...villainCards, ...curBoard]);
        runoutsCount++;
        if (heroEval.score > villainEval.score) heroWins++;
        else if (heroEval.score < villainEval.score) villainWins++;
        else ties++;
      }
    }
  } else {
    // Preflop: Monte Carlo
    const targetSamples = Math.min(maxIterations, 2500);
    const n = remainingDeck.length;

    for (let i = 0; i < targetSamples; i++) {
      const availCopy = [...remainingDeck];
      const chosenBoard: Card[] = [];
      for (let k = 0; k < 5; k++) {
        const pickIdx = Math.floor(Math.random() * availCopy.length);
        chosenBoard.push(availCopy[pickIdx]);
        availCopy.splice(pickIdx, 1);
      }

      const heroEval = evaluateHand([...heroCards, ...chosenBoard]);
      const villainEval = evaluateHand([...villainCards, ...chosenBoard]);
      runoutsCount++;
      if (heroEval.score > villainEval.score) heroWins++;
      else if (heroEval.score < villainEval.score) villainWins++;
      else ties++;
    }
  }

  const total = runoutsCount || 1;
  const heroEquity = Math.round(((heroWins + ties / 2) / total) * 1000) / 10;
  const villainEquity = Math.round(((villainWins + ties / 2) / total) * 1000) / 10;
  const tieEquity = Math.round((ties / total) * 1000) / 10;

  return {
    heroEquity,
    villainEquity,
    tieEquity,
    runoutsCount,
    heroWins,
    villainWins,
    ties
  };
}

// =============================================================================
// MULTIWAY (MW) MONTE CARLO EQUITY ENGINE
// True simultaneous multi-range equity with full cross-player card removal
// and exact 1/K split-pot share division.
// =============================================================================

export interface MultiwayVillainSpec {
  id: string;
  label: string;
  position: string;
  color: string;
  exactCards?: [Card, Card];
  rangeWeights?: Record<string, number>;
  comboWeights?: Record<string, number>;
}

export interface MultiwayPlayerEquity {
  id: string;
  label: string;
  position: string;
  color: string;
  isHero: boolean;
  equity: number; // % including exact split-pot share (e.g. 41.3)
  winPct: number; // % outright wins
  tiePct: number; // % tied pots
  comboCount: number; // alive combos in range (1 for Hero / exact cards)
}

export interface MultiwayEquityResult {
  heroEquity: number;
  players: MultiwayPlayerEquity[];
  runoutsCount: number;
  isMultiway: boolean;
}

const RANK_INDEX_MAP: Record<string, number> = {
  '2': 0, '3': 1, '4': 2, '5': 3, '6': 4, '7': 5, '8': 6,
  '9': 7, 'T': 8, 'J': 9, 'Q': 10, 'K': 11, 'A': 12
};
const SUIT_INDEX_MAP: Record<string, number> = { s: 0, h: 1, d: 2, c: 3 };

function cardToIdx(c: Card): number {
  return (RANK_INDEX_MAP[c.rank] ?? 0) * 4 + (SUIT_INDEX_MAP[c.suit] ?? 0);
}

interface IndexedWeightedCombo {
  combo: [Card, Card];
  c0: number;
  c1: number;
  weight: number;
}

function sampleWeightedCombo(
  combos: IndexedWeightedCombo[],
  prefixWeights: Float64Array,
  totalWeight: number
): IndexedWeightedCombo {
  const target = Math.random() * totalWeight;
  let lo = 0;
  let hi = combos.length - 1;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (prefixWeights[mid] < target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return combos[lo];
}

export function calculateMultiwayEquity(
  heroCards: [Card, Card],
  board: Card[],
  villains: MultiwayVillainSpec[],
  maxIterations = 1800,
  heroPosition = 'Hero'
): MultiwayEquityResult {
  const fullDeck = getFullDeck();
  const deckByIdx: Card[] = new Array(52);
  for (const c of fullDeck) {
    deckByIdx[cardToIdx(c)] = c;
  }

  const baseDead: Card[] = [...heroCards, ...board];

  // Build weighted alive combo pools per villain
  interface PreparedVillain {
    spec: MultiwayVillainSpec;
    origIndex: number;
    combos: IndexedWeightedCombo[];
    prefixWeights: Float64Array;
    totalWeight: number;
    aliveComboCount: number;
  }

  const prepared: PreparedVillain[] = [];
  for (let idx = 0; idx < villains.length; idx++) {
    const v = villains[idx];
    const combos: IndexedWeightedCombo[] = [];

    if (v.exactCards) {
      if (!isComboBlocked(v.exactCards, baseDead)) {
        combos.push({
          combo: v.exactCards,
          c0: cardToIdx(v.exactCards[0]),
          c1: cardToIdx(v.exactCards[1]),
          weight: 100
        });
      }
    } else if (v.comboWeights && Object.keys(v.comboWeights).length > 0) {
      for (const [comboStr, w] of Object.entries(v.comboWeights)) {
        if (!w || w <= 0) continue;
        const combo = stringToCombo(comboStr);
        if (!isComboBlocked(combo, baseDead)) {
          combos.push({ combo, c0: cardToIdx(combo[0]), c1: cardToIdx(combo[1]), weight: w });
        }
      }
    } else {
      const alive = getAliveWeightedCombos(v.rangeWeights || {}, baseDead);
      for (const item of alive) {
        combos.push({
          combo: item.combo,
          c0: cardToIdx(item.combo[0]),
          c1: cardToIdx(item.combo[1]),
          weight: item.weight
        });
      }
    }

    if (combos.length === 0) continue;

    const prefixWeights = new Float64Array(combos.length);
    let sumW = 0;
    for (let k = 0; k < combos.length; k++) {
      sumW += combos[k].weight;
      prefixWeights[k] = sumW;
    }

    prepared.push({
      spec: v,
      origIndex: idx,
      combos,
      prefixWeights,
      totalWeight: sumW,
      aliveComboCount: v.exactCards ? 1 : Math.round((sumW / 100) * 10) / 10
    });
  }

  const heroBase: MultiwayPlayerEquity = {
    id: 'hero',
    label: `${heroPosition} · YOU`,
    position: heroPosition,
    color: '#10B981',
    isHero: true,
    equity: 100,
    winPct: 100,
    tiePct: 0,
    comboCount: 1
  };

  if (prepared.length === 0) {
    return {
      heroEquity: 100,
      players: [heroBase],
      runoutsCount: 1,
      isMultiway: false
    };
  }

  // Sample tightest ranges first to minimize card-removal rejections
  const samplingOrder = [...prepared].sort((a, b) => a.combos.length - b.combos.length);
  const numPlayers = 1 + prepared.length; // index 0 = Hero, 1..N = prepared[orig order]

  const shareSums = new Float64Array(numPlayers);
  const outrightWins = new Float64Array(numPlayers);
  const tieCounts = new Float64Array(numPlayers);

  const heroIdx0 = cardToIdx(heroCards[0]);
  const heroIdx1 = cardToIdx(heroCards[1]);
  const boardIdxs = board.map(cardToIdx);
  const cardsNeeded = Math.max(0, 5 - board.length);

  const used = new Uint8Array(52);
  const chosenCombos: ([Card, Card] | null)[] = new Array(prepared.length).fill(null);
  const scores = new Float64Array(numPlayers);
  const availDeck = new Int32Array(52);
  const runoutBoard: Card[] = new Array(5);
  for (let b = 0; b < board.length; b++) {
    runoutBoard[b] = board[b];
  }

  const indexInPrepared = new Map<PreparedVillain, number>();
  prepared.forEach((pv, i) => indexInPrepared.set(pv, i));

  let validRunouts = 0;
  const maxAttempts = maxIterations * 3;
  let attempts = 0;

  while (validRunouts < maxIterations && attempts < maxAttempts) {
    attempts++;
    used.fill(0);
    used[heroIdx0] = 1;
    used[heroIdx1] = 1;
    for (let b = 0; b < boardIdxs.length; b++) {
      used[boardIdxs[b]] = 1;
    }

    // Draw non-overlapping combos for all villains simultaneously
    let collisionFailed = false;
    for (let s = 0; s < samplingOrder.length; s++) {
      const pv = samplingOrder[s];
      let picked: IndexedWeightedCombo | null = null;

      if (pv.combos.length === 1) {
        const only = pv.combos[0];
        if (used[only.c0] === 0 && used[only.c1] === 0) {
          picked = only;
        }
      } else {
        for (let retry = 0; retry < 12; retry++) {
          const cand = sampleWeightedCombo(pv.combos, pv.prefixWeights, pv.totalWeight);
          if (used[cand.c0] === 0 && used[cand.c1] === 0) {
            picked = cand;
            break;
          }
        }
      }

      if (!picked) {
        collisionFailed = true;
        break;
      }

      used[picked.c0] = 1;
      used[picked.c1] = 1;
      chosenCombos[indexInPrepared.get(pv)!] = picked.combo;
    }

    if (collisionFailed) continue;

    // Deal remaining board cards from unused deck
    if (cardsNeeded > 0) {
      let availLen = 0;
      for (let c = 0; c < 52; c++) {
        if (used[c] === 0) {
          availDeck[availLen++] = c;
        }
      }
      if (availLen < cardsNeeded) continue;

      for (let k = 0; k < cardsNeeded; k++) {
        const swapIdx = k + Math.floor(Math.random() * (availLen - k));
        const tmp = availDeck[k];
        availDeck[k] = availDeck[swapIdx];
        availDeck[swapIdx] = tmp;
        runoutBoard[board.length + k] = deckByIdx[availDeck[k]];
      }
    }

    // Evaluate Hero + every villain on the 5-card runout
    scores[0] = evaluateHand([heroCards[0], heroCards[1], runoutBoard[0], runoutBoard[1], runoutBoard[2], runoutBoard[3], runoutBoard[4]]).score;
    let maxScore = scores[0];

    for (let v = 0; v < prepared.length; v++) {
      const vc = chosenCombos[v]!;
      const sc = evaluateHand([vc[0], vc[1], runoutBoard[0], runoutBoard[1], runoutBoard[2], runoutBoard[3], runoutBoard[4]]).score;
      scores[1 + v] = sc;
      if (sc > maxScore) maxScore = sc;
    }

    // Count tied winners and award exact 1/K pot share
    let winnersCount = 0;
    for (let p = 0; p < numPlayers; p++) {
      if (scores[p] === maxScore) winnersCount++;
    }

    const share = 1 / winnersCount;
    for (let p = 0; p < numPlayers; p++) {
      if (scores[p] === maxScore) {
        shareSums[p] += share;
        if (winnersCount === 1) {
          outrightWins[p] += 1;
        } else {
          tieCounts[p] += 1;
        }
      }
    }

    validRunouts++;
  }

  if (validRunouts === 0) {
    const evenEq = Math.round((100 / numPlayers) * 10) / 10;
    return {
      heroEquity: evenEq,
      players: [
        { ...heroBase, equity: evenEq, winPct: evenEq, tiePct: 0 },
        ...prepared.map(pv => ({
          id: pv.spec.id,
          label: pv.spec.label,
          position: pv.spec.position,
          color: pv.spec.color,
          isHero: false,
          equity: evenEq,
          winPct: evenEq,
          tiePct: 0,
          comboCount: pv.aliveComboCount
        }))
      ],
      runoutsCount: 0,
      isMultiway: prepared.length >= 2
    };
  }

  const playersOut: MultiwayPlayerEquity[] = [
    {
      ...heroBase,
      equity: Math.round((shareSums[0] / validRunouts) * 1000) / 10,
      winPct: Math.round((outrightWins[0] / validRunouts) * 1000) / 10,
      tiePct: Math.round((tieCounts[0] / validRunouts) * 1000) / 10
    },
    ...prepared.map((pv, i) => ({
      id: pv.spec.id,
      label: pv.spec.label,
      position: pv.spec.position,
      color: pv.spec.color,
      isHero: false,
      equity: Math.round((shareSums[1 + i] / validRunouts) * 1000) / 10,
      winPct: Math.round((outrightWins[1 + i] / validRunouts) * 1000) / 10,
      tiePct: Math.round((tieCounts[1 + i] / validRunouts) * 1000) / 10,
      comboCount: pv.aliveComboCount
    }))
  ];

  return {
    heroEquity: playersOut[0].equity,
    players: playersOut,
    runoutsCount: validRunouts,
    isMultiway: prepared.length >= 2
  };
}
