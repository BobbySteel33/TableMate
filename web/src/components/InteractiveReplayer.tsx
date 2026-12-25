import React, { useState, useMemo, useEffect, useRef } from 'react';
import {
  HandRecord,
  Player,
  Street,
  Card,
  MatrixActionType,
  StreetRangeSelection
} from '../types/poker';
import { ReplayerTable } from './ReplayerTable';
import { ReplayerActionTimeline } from './ReplayerActionTimeline';
import { StreetNarrowingPanel } from './StreetNarrowingPanel';
import {
  EquityDrawer,
  StreetEquityData,
  EquityCalcMode,
  ActiveVillainEquityOption
} from './EquityDrawer';
import { RangeMatrixModal } from './RangeMatrixModal';
import { CardView } from './CardView';
import {
  calculateEquity,
  calculateMultiwayEquity,
  MultiwayEquityResult,
  MultiwayVillainSpec
} from '../utils/equityEngine';
import {
  applyNarrowingToCombos,
  expandMatrixWeightsToComboWeights,
  summarizeComboWeightsToMatrixWeights,
  countAliveCombosFromComboWeights
} from '../utils/narrowingEngine';
import {
  PRESET_LIBRARY,
  RangePreset,
  HAND_MAP,
  comboToString,
  isComboBlocked,
  formatRangeToString,
  comboStringToMatrixName,
  calculateRangeMetrics
} from '../utils/rangeMatrixUtils';
import { formatPlayerLabel, getPlayerColor } from '../utils/playerColors';
import { ensureStreetDealActions } from '../utils/replayerTimeline';
import {
  ChevronLeft,
  Sliders,
  Trash2,
  FilePlus2,
  Users,
  CheckSquare,
  Square
} from 'lucide-react';
import { isHandMissingDetails } from '../utils/supabaseTableMateSync';

interface InteractiveReplayerProps {
  hand: HandRecord;
  onBackToLibrary: () => void;
  onUpdateHand: (updatedHand: HandRecord) => void;
  onDeleteHand?: (handId: string) => void;
  onFillHandDetails?: () => void;
  currencyMode: 'BB' | '$';
  fourColorDeck: boolean;
  customPresets: RangePreset[];
  onSaveCustomPreset: (preset: RangePreset) => void;
}

export const InteractiveReplayer: React.FC<InteractiveReplayerProps> = ({
  hand,
  onBackToLibrary,
  onUpdateHand,
  onDeleteHand,
  onFillHandDetails,
  currencyMode,
  fourColorDeck,
  customPresets,
  onSaveCustomPreset
}) => {
  const [currentActionIndex, setCurrentActionIndex] = useState(0);
  const [currentCurrencyMode, setCurrentCurrencyMode] = useState<'BB' | '$'>(currencyMode);
  const [activeRightTab, setActiveRightTab] = useState<'range' | 'equity' | 'notes'>('range');
  const [equityMode, setEquityMode] = useState<EquityCalcMode>('multiway');
  const [hasManualEquityMode, setHasManualEquityMode] = useState(false);
  const [excludedVillainIds, setExcludedVillainIds] = useState<Set<string>>(new Set());
  const [showVillainCards, setShowVillainCards] = useState<boolean>(false);
  const [isMatrixModalOpen, setIsMatrixModalOpen] = useState(false);
  const [handNotes, setHandNotes] = useState(hand.notes || '');
  const [newTagInput, setNewTagInput] = useState('');
  const [isAddingTag, setIsAddingTag] = useState(false);

  // Ensure every dealt Flop, Turn, and River has its own dedicated Dealer step before first street action
  const displayActions = useMemo(() => ensureStreetDealActions(hand).actions, [hand]);

  // Hovered narrowing category/bucket to light up specific combos on floating grid
  const [hoveredBucket, setHoveredBucket] = useState<{
    label: string;
    combos: string[];
  } | null>(null);

  const hoveredMatrixHandNames = useMemo(() => {
    if (!hoveredBucket || !hoveredBucket.combos || hoveredBucket.combos.length === 0) {
      return null;
    }
    const set = new Set<string>();
    for (const c of hoveredBucket.combos) {
      set.add(comboStringToMatrixName(c));
    }
    return set;
  }, [hoveredBucket]);

  const handleUpdatePlayerAvatar = (playerId: string, avatarId: string, archetype: any) => {
    const updatedPlayers = hand.players.map(p => {
      if (p.id === playerId) {
        return { ...p, avatarSeed: avatarId, archetype };
      }
      return p;
    });
    const updatedHand = { ...hand, players: updatedPlayers };
    onUpdateHand(updatedHand);
  };

  // Active villains (players other than Hero)
  const villains = useMemo(() => {
    return hand.players.filter(p => !p.isHero);
  }, [hand.players]);

  // Default to the primary opponent who stayed in the hand furthest (e.g., reached showdown / didn't fold)
  const defaultVillainId = useMemo(() => {
    if (villains.length === 0) return '';
    const foldedSeats = new Set<number>();
    const lastActionIndexBySeat: Record<number, number> = {};
    displayActions.forEach((act, idx) => {
      if (act.playerName === 'Dealer') return;
      lastActionIndexBySeat[act.playerSeat] = idx;
      if (act.actionType === 'fold') foldedSeats.add(act.playerSeat);
    });

    // Prefer an unfolded villain who has showdown cards or acted latest
    const unfoldedVillains = villains.filter(
      v => !foldedSeats.has(v.seatNumber) && lastActionIndexBySeat[v.seatNumber] !== undefined
    );
    if (unfoldedVillains.length > 0) {
      unfoldedVillains.sort(
        (a, b) => (lastActionIndexBySeat[b.seatNumber] ?? -1) - (lastActionIndexBySeat[a.seatNumber] ?? -1)
      );
      return unfoldedVillains[0].id;
    }

    // Fallback to villain with showdown cards
    const showdownVillain = villains.find(
      v => v.cards || hand.showdownCards?.[v.name] || hand.showdownCards?.[v.position]
    );
    if (showdownVillain) return showdownVillain.id;

    return villains[0].id;
  }, [villains, displayActions, hand.showdownCards]);

  const [selectedVillainId, setSelectedVillainId] = useState<string>(defaultVillainId);

  const selectedVillain = useMemo(() => {
    return hand.players.find(p => p.id === selectedVillainId) || villains[0] || null;
  }, [hand.players, selectedVillainId, villains]);

  // Current action & street
  const currentAction = displayActions[currentActionIndex] || displayActions[0] || null;
  const currentStreet: Street = currentAction?.street || 'preflop';

  // Clear highlighted bucket on street or villain change
  useEffect(() => {
    setHoveredBucket(null);
  }, [currentStreet, selectedVillainId]);

  // Visible board cards at current street
  const visibleBoard = useMemo(() => {
    if (currentStreet === 'preflop') return [];
    if (currentStreet === 'flop') return hand.board.slice(0, 3);
    if (currentStreet === 'turn') return hand.board.slice(0, 4);
    return hand.board.slice(0, 5);
  }, [currentStreet, hand.board]);

  // Dead cards for equity and range matrix: Hero cards + visible board cards
  const deadCards = useMemo(() => {
    return [...hand.heroCards, ...visibleBoard];
  }, [hand.heroCards, visibleBoard]);

  const STREET_ORDER: Street[] = ['preflop', 'flop', 'turn', 'river'];

  const getBoardForStreet = (street: Street): Card[] => {
    if (street === 'preflop') return [];
    if (street === 'flop') return hand.board.slice(0, 3);
    if (street === 'turn') return hand.board.slice(0, 4);
    return hand.board.slice(0, 5);
  };

  // Maintain street-by-street range assignments for villains with exact per-combo weights
  const [villainStreetRanges, setVillainStreetRanges] = useState<Record<string, Record<Street, StreetRangeSelection>>>(() => {
    const buildStreetChain = (
      pfWeights: Record<string, number>,
      savedRanges?: Partial<Record<Street, StreetRangeSelection>>
    ): Record<Street, StreetRangeSelection> => {
      const pfDead = [...hand.heroCards];
      const pfComboWeights = expandMatrixWeightsToComboWeights(pfWeights, pfDead);
      const pfSaved = savedRanges?.preflop;
      const pf: StreetRangeSelection = {
        rangeStr: formatRangeToString(pfWeights),
        weights: { ...pfWeights },
        baseWeights: { ...pfWeights },
        comboWeights: pfComboWeights,
        baseComboWeights: { ...pfComboWeights },
        actionTypes: pfSaved?.actionTypes,
        notes: pfSaved?.notes,
        narrowingBuckets: {}
      };

      const chain: Record<Street, StreetRangeSelection> = {
        preflop: pf,
        flop: { rangeStr: pf.rangeStr, weights: { ...pfWeights }, narrowingBuckets: {} },
        turn: { rangeStr: pf.rangeStr, weights: { ...pfWeights }, narrowingBuckets: {} },
        river: { rangeStr: pf.rangeStr, weights: { ...pfWeights }, narrowingBuckets: {} }
      };

      for (let i = 1; i < STREET_ORDER.length; i++) {
        const st = STREET_ORDER[i];
        const prevSt = STREET_ORDER[i - 1];
        const savedSt = savedRanges?.[st];
        const stBoard = getBoardForStreet(st);
        const stDead = [...hand.heroCards, ...stBoard];

        // If already saved with exact comboWeights, preserve directly; otherwise rebuild cleanly from predecessor
        if (savedSt?.comboWeights && Object.keys(savedSt.comboWeights).length > 0) {
          chain[st] = {
            ...savedSt,
            baseWeights: savedSt.baseWeights || { ...chain[prevSt].weights },
            baseComboWeights: savedSt.baseComboWeights || { ...(chain[prevSt].comboWeights || {}) },
            narrowingBuckets: savedSt.narrowingBuckets || {}
          };
          continue;
        }

        const incomingWeights = { ...chain[prevSt].weights };
        const incomingCombos = { ...(chain[prevSt].comboWeights || {}) };
        const buckets = savedSt?.narrowingBuckets || {};
        const hasDisabled = Object.values(buckets).some(val => val === false);

        if (hasDisabled && stBoard.length >= 3) {
          const { comboWeights, matrixWeights } = applyNarrowingToCombos(
            incomingWeights,
            stBoard,
            stDead,
            buckets,
            incomingCombos
          );
          chain[st] = {
            ...savedSt,
            rangeStr: formatRangeToString(matrixWeights),
            weights: matrixWeights,
            baseWeights: incomingWeights,
            comboWeights,
            baseComboWeights: incomingCombos,
            narrowingBuckets: buckets
          };
        } else {
          // Filter dead cards from incoming combos for this street
          const aliveIncomingCombos = { ...incomingCombos };
          const matrixWeights = summarizeComboWeightsToMatrixWeights(aliveIncomingCombos, stDead);
          chain[st] = {
            ...savedSt,
            rangeStr: formatRangeToString(matrixWeights),
            weights: matrixWeights,
            baseWeights: incomingWeights,
            comboWeights: aliveIncomingCombos,
            baseComboWeights: incomingCombos,
            narrowingBuckets: buckets
          };
        }
      }

      return chain;
    };

    const initial: Record<string, Record<Street, StreetRangeSelection>> = {};
    for (const v of villains) {
      const saved = hand.villainRanges?.[v.id];
      if (saved && saved.preflop) {
        initial[v.id] = buildStreetChain(saved.preflop.weights, saved);
        continue;
      }

      // Default preflop weights from preset (e.g. BTN or Live Cash)
      const defaultPreset = PRESET_LIBRARY.find(p => p.name === v.position) || PRESET_LIBRARY[2];
      const pWeights: Record<string, number> = {};
      defaultPreset.hands.forEach(h => { pWeights[h] = 100; });
      initial[v.id] = buildStreetChain(pWeights);
    }
    return initial;
  });

  const villainStreetRangesRef = useRef(villainStreetRanges);
  villainStreetRangesRef.current = villainStreetRanges;

  // Cascade a street's updated combo weights forward through all subsequent streets (preflop -> flop -> turn -> river)
  const cascadeVillainStreetRanges = (
    existingVillainRanges: Record<Street, StreetRangeSelection>,
    fromStreet: Street,
    updatedFromStreet: StreetRangeSelection
  ): Record<Street, StreetRangeSelection> => {
    const updated: Record<Street, StreetRangeSelection> = {
      ...existingVillainRanges,
      [fromStreet]: updatedFromStreet
    };

    const startIdx = STREET_ORDER.indexOf(fromStreet);
    for (let i = startIdx + 1; i < STREET_ORDER.length; i++) {
      const nextStreet = STREET_ORDER[i];
      const prevStreet = STREET_ORDER[i - 1];
      const incomingWeights = { ...(updated[prevStreet]?.weights || {}) };
      const incomingCombos = {
        ...(updated[prevStreet]?.comboWeights ||
          expandMatrixWeightsToComboWeights(incomingWeights, hand.heroCards))
      };
      const existingNext = updated[nextStreet] || { rangeStr: '', weights: {}, narrowingBuckets: {} };
      const nextBuckets = existingNext.narrowingBuckets || {};
      const hasDisabledBucket = Object.values(nextBuckets).some(val => val === false);
      const nextBoard = getBoardForStreet(nextStreet);
      const nextDeadCards = [...hand.heroCards, ...nextBoard];

      let nextComboWeights: Record<string, number>;
      let nextMatrixWeights: Record<string, number>;

      if (hasDisabledBucket && nextBoard.length >= 3) {
        const res = applyNarrowingToCombos(
          incomingWeights,
          nextBoard,
          nextDeadCards,
          nextBuckets,
          incomingCombos
        );
        nextComboWeights = res.comboWeights;
        nextMatrixWeights = res.matrixWeights;
      } else {
        nextComboWeights = { ...incomingCombos };
        nextMatrixWeights = summarizeComboWeightsToMatrixWeights(nextComboWeights, nextDeadCards);
      }

      updated[nextStreet] = {
        ...existingNext,
        baseWeights: { ...incomingWeights },
        baseComboWeights: { ...incomingCombos },
        weights: nextMatrixWeights,
        comboWeights: nextComboWeights,
        rangeStr: formatRangeToString(nextMatrixWeights)
      };
    }

    return updated;
  };

  // Update local range state and persist onto the hand record in storage
  const commitVillainRanges = (
    updater: (
      prev: Record<string, Record<Street, StreetRangeSelection>>
    ) => Record<string, Record<Street, StreetRangeSelection>>
  ) => {
    const next = updater(villainStreetRangesRef.current);
    villainStreetRangesRef.current = next;
    setVillainStreetRanges(next);
    onUpdateHand({ ...hand, villainRanges: next });
  };

  // Current selected villain's active range data for current street
  const activeVillainRange = useMemo(() => {
    if (!selectedVillain) {
      return {
        weights: {},
        baseWeights: {},
        comboWeights: undefined,
        baseComboWeights: undefined,
        bucketState: {},
        actionTypes: {},
        notes: ''
      };
    }
    const vRanges = villainStreetRanges[selectedVillain.id];
    const sRange = vRanges?.[currentStreet];
    return {
      weights: sRange?.weights || {},
      baseWeights: sRange?.baseWeights || sRange?.weights || {},
      comboWeights: sRange?.comboWeights,
      baseComboWeights: sRange?.baseComboWeights || sRange?.comboWeights,
      bucketState: sRange?.narrowingBuckets || {},
      actionTypes: sRange?.actionTypes || {},
      notes: sRange?.notes || ''
    };
  }, [selectedVillain, villainStreetRanges, currentStreet]);

  // Determine active (unfolded) villains still in the pot at currentActionIndex
  const activeUnfoldedVillains = useMemo(() => {
    const foldedByCurrent = new Set<number>();
    const foldedPreflopEver = new Set<number>();
    const voluntarySeats = new Set<number>();
    const anyActionSeats = new Set<number>();

    displayActions.forEach((act, idx) => {
      if (act.playerName === 'Dealer') return;
      anyActionSeats.add(act.playerSeat);
      if (act.street === 'preflop' && act.actionType === 'fold') {
        foldedPreflopEver.add(act.playerSeat);
      }
      if (
        act.actionType === 'call' ||
        act.actionType === 'bet' ||
        act.actionType === 'raise' ||
        act.actionType === 'all-in'
      ) {
        voluntarySeats.add(act.playerSeat);
      }
      if (idx <= currentActionIndex && act.actionType === 'fold') {
        foldedByCurrent.add(act.playerSeat);
      }
    });

    // Exclude villains who already folded at this step; during early preflop also skip pure preflop folders who never put money in
    const inPot = villains.filter(v => {
      if (!anyActionSeats.has(v.seatNumber)) return false;
      if (foldedByCurrent.has(v.seatNumber)) return false;
      if (currentStreet === 'preflop' && foldedPreflopEver.has(v.seatNumber) && !voluntarySeats.has(v.seatNumber)) {
        return false;
      }
      return true;
    });

    if (inPot.length > 0) return inPot;
    return selectedVillain ? [selectedVillain] : villains.slice(0, 1);
  }, [villains, displayActions, currentActionIndex, currentStreet, selectedVillain]);

  // Auto-default to Multiway (MW) whenever 2+ active villains are in the pot (unless user manually switched)
  useEffect(() => {
    if (hasManualEquityMode) {
      if (equityMode === 'multiway' && activeUnfoldedVillains.length < 2) {
        setEquityMode('hu');
      }
      return;
    }
    if (activeUnfoldedVillains.length >= 2) {
      setEquityMode('multiway');
    } else {
      setEquityMode('hu');
    }
  }, [activeUnfoldedVillains.length, hasManualEquityMode, equityMode]);

  const handleToggleEquityMode = (mode: EquityCalcMode) => {
    setHasManualEquityMode(true);
    setEquityMode(mode);
  };

  const handleToggleIncludeVillain = (villainId: string) => {
    setExcludedVillainIds(prev => {
      const next = new Set(prev);
      if (next.has(villainId)) {
        next.delete(villainId);
      } else {
        // Keep at least 1 opponent included
        const currentlyIncluded = activeUnfoldedVillains.filter(v => !prev.has(v.id));
        if (currentlyIncluded.length <= 1) return prev;
        next.add(villainId);
      }
      return next;
    });
  };

  const handleJumpToNarrowVillain = (villainId: string) => {
    setSelectedVillainId(villainId);
    setActiveRightTab('range');
  };

  // Helper to build MultiwayVillainSpec list for a given street
  const buildVillainSpecsForStreet = (
    street: Street,
    mode: EquityCalcMode
  ): MultiwayVillainSpec[] => {
    const stBoard = getBoardForStreet(street);

    if (mode === 'cards') {
      const target = selectedVillain || activeUnfoldedVillains[0];
      if (!target) return [];
      const exactCards =
        target.cards ||
        hand.showdownCards?.[target.name] ||
        hand.showdownCards?.[target.position] ||
        (hand.showdownCards && Object.values(hand.showdownCards)[0]);
      if (!exactCards) return [];
      const pIdx = hand.players.findIndex(p => p.id === target.id);
      return [
        {
          id: target.id,
          label: formatPlayerLabel(target),
          position: target.position,
          color: getPlayerColor(target, pIdx >= 0 ? pIdx : 0),
          exactCards
        }
      ];
    }

    const targetVillains =
      mode === 'multiway' && activeUnfoldedVillains.length >= 2
        ? activeUnfoldedVillains.filter(v => !excludedVillainIds.has(v.id))
        : selectedVillain
        ? [selectedVillain]
        : activeUnfoldedVillains.slice(0, 1);

    const effectiveList =
      targetVillains.length > 0
        ? targetVillains
        : selectedVillain
        ? [selectedVillain]
        : activeUnfoldedVillains.slice(0, 1);

    return effectiveList.map(v => {
      const pIdx = hand.players.findIndex(p => p.id === v.id);
      const vRanges = villainStreetRanges[v.id];
      const stData =
        vRanges?.[street] ||
        (street === 'river' ? vRanges?.turn || vRanges?.flop || vRanges?.preflop : null) ||
        (street === 'turn' ? vRanges?.flop || vRanges?.preflop : null) ||
        (street === 'flop' ? vRanges?.preflop : null) ||
        vRanges?.preflop;
      return {
        id: v.id,
        label: formatPlayerLabel(v),
        position: v.position,
        color: getPlayerColor(v, pIdx >= 0 ? pIdx : 0),
        rangeWeights: stData?.weights || {},
        comboWeights: stData?.comboWeights
      };
    });
  };

  // Options list for checkboxes in EquityDrawer and right Equity tab
  const activeVillainOptions: ActiveVillainEquityOption[] = useMemo(() => {
    return activeUnfoldedVillains.map(v => {
      const pIdx = hand.players.findIndex(p => p.id === v.id);
      const stData = villainStreetRanges[v.id]?.[currentStreet] || villainStreetRanges[v.id]?.preflop;
      const combos = stData?.comboWeights
        ? countAliveCombosFromComboWeights(stData.comboWeights, deadCards)
        : calculateRangeMetrics(stData?.weights || {}, deadCards).totalCombos;
      return {
        id: v.id,
        label: formatPlayerLabel(v),
        position: v.position,
        color: getPlayerColor(v, pIdx >= 0 ? pIdx : 0),
        comboCount: combos,
        included: !excludedVillainIds.has(v.id)
      };
    });
  }, [activeUnfoldedVillains, hand.players, villainStreetRanges, currentStreet, deadCards, excludedVillainIds]);

  // Live current-street Multiway (or HU / exact cards) equity breakdown
  const currentMultiwayEquity: MultiwayEquityResult = useMemo(() => {
    const specs = buildVillainSpecsForStreet(currentStreet, equityMode);
    if (specs.length === 1 && equityMode === 'cards' && specs[0].exactCards) {
      const res = calculateEquity(hand.heroCards, visibleBoard, { exactCards: specs[0].exactCards }, 2000);
      return {
        heroEquity: res.heroEquity,
        runoutsCount: res.runoutsCount,
        isMultiway: false,
        players: [
          {
            id: 'hero',
            label: `${hand.heroPosition} · YOU`,
            position: hand.heroPosition,
            color: '#10B981',
            isHero: true,
            equity: res.heroEquity,
            winPct: res.heroEquity,
            tiePct: res.tieEquity,
            comboCount: 1
          },
          {
            id: specs[0].id,
            label: specs[0].label,
            position: specs[0].position,
            color: specs[0].color,
            isHero: false,
            equity: res.villainEquity,
            winPct: res.villainEquity,
            tiePct: res.tieEquity,
            comboCount: 1
          }
        ]
      };
    }

    return calculateMultiwayEquity(
      hand.heroCards,
      visibleBoard,
      specs,
      specs.length >= 2 ? 1800 : 1400,
      hand.heroPosition
    );
  }, [
    hand.heroCards,
    hand.heroPosition,
    hand.players,
    hand.showdownCards,
    visibleBoard,
    currentStreet,
    equityMode,
    activeUnfoldedVillains,
    selectedVillain,
    villainStreetRanges,
    excludedVillainIds
  ]);

  // Calculate live Hero equities across all 4 streets (matching active MW / HU / Cards mode)
  const streetEquities: StreetEquityData = useMemo(() => {
    const calcForStreet = (st: Street): number => {
      if (st === currentStreet) return currentMultiwayEquity.heroEquity;
      const stBoard = getBoardForStreet(st);
      const specs = buildVillainSpecsForStreet(st, equityMode);
      if (specs.length === 0) return 100;
      if (specs.length === 1 && equityMode === 'cards' && specs[0].exactCards) {
        return calculateEquity(hand.heroCards, stBoard, { exactCards: specs[0].exactCards }, 1000).heroEquity;
      }
      return calculateMultiwayEquity(hand.heroCards, stBoard, specs, 700, hand.heroPosition).heroEquity;
    };

    return {
      preflop: calcForStreet('preflop'),
      flop: calcForStreet('flop'),
      turn: calcForStreet('turn'),
      river: calcForStreet('river')
    };
  }, [
    currentStreet,
    currentMultiwayEquity.heroEquity,
    hand.heroCards,
    hand.heroPosition,
    hand.board,
    hand.players,
    hand.showdownCards,
    equityMode,
    activeUnfoldedVillains,
    selectedVillain,
    villainStreetRanges,
    excludedVillainIds
  ]);

  // Current active hero equity
  const currentHeroEquity = currentMultiwayEquity.heroEquity;

  // Per-street range summary strings for EquityDrawer
  const villainRangeStrings: Record<Street, string> = useMemo(() => {
    const formatStreetStr = (st: Street): string => {
      const specs = buildVillainSpecsForStreet(st, equityMode);
      if (specs.length === 0) return '';
      if (specs.length === 1) {
        const vId = specs[0].id;
        return villainStreetRanges[vId]?.[st]?.rangeStr || '';
      }
      return specs
        .map(sp => {
          const rStr = villainStreetRanges[sp.id]?.[st]?.rangeStr || 'Default range';
          const shortStr = rStr.length > 42 ? `${rStr.slice(0, 42)}…` : rStr;
          return `${sp.label}: ${shortStr}`;
        })
        .join('  |  ');
    };
    return {
      preflop: formatStreetStr('preflop'),
      flop: formatStreetStr('flop'),
      turn: formatStreetStr('turn'),
      river: formatStreetStr('river')
    };
  }, [equityMode, activeUnfoldedVillains, selectedVillain, villainStreetRanges, excludedVillainIds]);

  // Narrowing bucket toggles
  const handleToggleBucket = (bucketId: string) => {
    if (!selectedVillain) return;

    commitVillainRanges(prev => {
      const vId = selectedVillain.id;
      const curStreetData = prev[vId]?.[currentStreet] || { weights: {}, rangeStr: '', narrowingBuckets: {} };
      const curBuckets = { ...(curStreetData.narrowingBuckets || {}) };
      const nextVal = curBuckets[bucketId] === undefined ? false : !curBuckets[bucketId];
      curBuckets[bucketId] = nextVal;

      const prevStreetObj = currentStreet === 'flop'
        ? prev[vId]?.preflop
        : currentStreet === 'turn'
        ? prev[vId]?.flop
        : prev[vId]?.turn;

      const streetBaseWeights = curStreetData.baseWeights || prevStreetObj?.weights || curStreetData.weights;
      const streetBaseCombos =
        curStreetData.baseComboWeights ||
        prevStreetObj?.comboWeights ||
        expandMatrixWeightsToComboWeights(streetBaseWeights, deadCards);

      const { comboWeights, matrixWeights } = applyNarrowingToCombos(
        streetBaseWeights,
        visibleBoard,
        deadCards,
        curBuckets,
        streetBaseCombos
      );

      const newStreetData: StreetRangeSelection = {
        ...curStreetData,
        baseWeights: { ...streetBaseWeights },
        baseComboWeights: { ...streetBaseCombos },
        weights: matrixWeights,
        comboWeights,
        narrowingBuckets: curBuckets,
        rangeStr: formatRangeToString(matrixWeights)
      };

      return {
        ...prev,
        [vId]: cascadeVillainStreetRanges(prev[vId], currentStreet, newStreetData)
      };
    });
  };

  const handleSetBucketStates = (newBucketStates: Record<string, boolean>) => {
    if (!selectedVillain) return;

    commitVillainRanges(prev => {
      const vId = selectedVillain.id;
      const curStreetData = prev[vId]?.[currentStreet] || { weights: {}, rangeStr: '', narrowingBuckets: {} };

      const prevStreetObj = currentStreet === 'flop'
        ? prev[vId]?.preflop
        : currentStreet === 'turn'
        ? prev[vId]?.flop
        : prev[vId]?.turn;

      const streetBaseWeights = curStreetData.baseWeights || prevStreetObj?.weights || curStreetData.weights;
      const streetBaseCombos =
        curStreetData.baseComboWeights ||
        prevStreetObj?.comboWeights ||
        expandMatrixWeightsToComboWeights(streetBaseWeights, deadCards);

      const { comboWeights, matrixWeights } = applyNarrowingToCombos(
        streetBaseWeights,
        visibleBoard,
        deadCards,
        newBucketStates,
        streetBaseCombos
      );

      const newStreetData: StreetRangeSelection = {
        ...curStreetData,
        baseWeights: { ...streetBaseWeights },
        baseComboWeights: { ...streetBaseCombos },
        weights: matrixWeights,
        comboWeights,
        narrowingBuckets: newBucketStates,
        rangeStr: formatRangeToString(matrixWeights)
      };

      return {
        ...prev,
        [vId]: cascadeVillainStreetRanges(prev[vId], currentStreet, newStreetData)
      };
    });
  };

  const handleSaveRangeFromMatrix = (
    newWeights: Record<string, number>,
    actionTypes: Record<string, MatrixActionType>,
    notes: string
  ) => {
    if (!selectedVillain) return;

    commitVillainRanges(prev => {
      const vId = selectedVillain.id;
      const curStreetData = prev[vId]?.[currentStreet] || { weights: {}, rangeStr: '' };
      const expandedCombos = expandMatrixWeightsToComboWeights(newWeights, deadCards);
      const updatedStreetData: StreetRangeSelection = {
        ...curStreetData,
        weights: { ...newWeights },
        baseWeights: { ...newWeights },
        comboWeights: expandedCombos,
        baseComboWeights: { ...expandedCombos },
        actionTypes,
        notes,
        narrowingBuckets: {},
        rangeStr: formatRangeToString(newWeights)
      };

      return {
        ...prev,
        [vId]: cascadeVillainStreetRanges(prev[vId], currentStreet, updatedStreetData)
      };
    });
  };

  const handleToggleVillainHand = (handName: string) => {
    if (!selectedVillain) return;

    commitVillainRanges(prev => {
      const vId = selectedVillain.id;
      const curStreetData = prev[vId]?.[currentStreet] || { weights: {}, rangeStr: '' };
      const currentVal = curStreetData.weights[handName] || 0;
      const handInfo = HAND_MAP[handName];

      const nextBaseWeights = { ...(curStreetData.baseWeights || curStreetData.weights) };
      const nextBaseCombos = {
        ...(curStreetData.baseComboWeights ||
          expandMatrixWeightsToComboWeights(nextBaseWeights, deadCards))
      };
      const nextComboWeights = {
        ...(curStreetData.comboWeights ||
          expandMatrixWeightsToComboWeights(curStreetData.weights, deadCards))
      };

      if (currentVal > 0) {
        delete nextBaseWeights[handName];
        if (handInfo) {
          for (const c of handInfo.combos) {
            const cStr = comboToString(c);
            delete nextBaseCombos[cStr];
            delete nextComboWeights[cStr];
          }
        }
      } else {
        nextBaseWeights[handName] = 100;
        if (handInfo) {
          for (const c of handInfo.combos) {
            if (isComboBlocked(c, deadCards)) continue;
            const cStr = comboToString(c);
            nextBaseCombos[cStr] = 100;
            nextComboWeights[cStr] = 100;
          }
        }
      }

      const nextMatrixWeights = summarizeComboWeightsToMatrixWeights(nextComboWeights, deadCards);

      const updatedStreetData: StreetRangeSelection = {
        ...curStreetData,
        weights: nextMatrixWeights,
        baseWeights: nextBaseWeights,
        comboWeights: nextComboWeights,
        baseComboWeights: nextBaseCombos,
        rangeStr: formatRangeToString(nextMatrixWeights)
      };

      return {
        ...prev,
        [vId]: cascadeVillainStreetRanges(prev[vId], currentStreet, updatedStreetData)
      };
    });
  };

  // Add custom tag to hand
  const handleAddTag = () => {
    if (!newTagInput.trim()) return;
    const updatedTags = Array.from(new Set([...(hand.tags || []), newTagInput.trim()]));
    const updated = { ...hand, tags: updatedTags };
    onUpdateHand(updated);
    setNewTagInput('');
    setIsAddingTag(false);
  };

  // Save notes
  const handleSaveNotes = () => {
    const updated = { ...hand, notes: handNotes };
    onUpdateHand(updated);
  };

  return (
    <div className="flex flex-col h-full bg-[#0D0E11] text-gray-200 select-none overflow-hidden">
      
      {/* Top Bar Header */}
      <div className="px-6 py-3 bg-[#13151D] border-b border-[#202533] flex items-center justify-between">
        
        {/* Left: Back button, Delete & Hand Info */}
        <div className="flex items-center space-x-3">
          <button
            onClick={onBackToLibrary}
            className="flex items-center space-x-1.5 px-3 py-1.5 rounded-lg bg-[#1C202C] hover:bg-[#252B3B] text-gray-300 hover:text-white text-xs font-semibold border border-[#2B303E] transition"
          >
            <ChevronLeft className="w-4 h-4" />
            <span>Library</span>
          </button>

          {onFillHandDetails && (() => {
            const missing = isHandMissingDetails(hand);
            return (
              <button
                onClick={onFillHandDetails}
                title="Fill in full hand history via Single-Hand Paste Parser or Gemini AI Voice"
                className={`flex items-center space-x-1.5 px-2.5 py-1.5 rounded-lg text-xs font-bold border transition ${
                  missing
                    ? 'bg-amber-500/20 hover:bg-amber-500 text-amber-300 hover:text-black border-amber-500/60 shadow-sm'
                    : 'bg-[#1C202C] hover:bg-[#252B3B] text-gray-300 hover:text-white border-[#2B303E]'
                }`}
              >
                <FilePlus2 className="w-3.5 h-3.5" />
                <span>{missing ? 'Fill Details' : 'Edit Details'}</span>
              </button>
            );
          })()}

          {onDeleteHand && (
            <button
              onClick={() => {
                if (window.confirm('Are you sure you want to delete this hand from your database?')) {
                  onDeleteHand(hand.id);
                }
              }}
              title="Delete this hand"
              className="flex items-center space-x-1 px-2.5 py-1.5 rounded-lg bg-[#1C202C] hover:bg-red-950/50 text-gray-400 hover:text-red-400 text-xs font-semibold border border-[#2B303E] hover:border-red-500/40 transition"
            >
              <Trash2 className="w-3.5 h-3.5" />
            </button>
          )}

          {/* Hand Details Capsule */}
          <div className="flex items-center space-x-2 text-xs">
            <span className="font-extrabold text-white">{hand.stakes}</span>
            <span className="text-gray-500">·</span>
            <span className="text-gray-300 font-semibold">Hero</span>
            <div className="flex space-x-1">
              <CardView card={hand.heroCards[0]} size="xs" fourColorDeck={fourColorDeck} />
              <CardView card={hand.heroCards[1]} size="xs" fourColorDeck={fourColorDeck} />
            </div>
            <span className="font-bold text-primary">({hand.heroPosition})</span>

            {/* Pot type badge */}
            <span className="px-2 py-0.5 rounded text-[10px] font-black uppercase tracking-wider bg-[#222736] text-primary border border-primary/30 ml-2">
              {hand.potType}
            </span>

            {/* Effective stack */}
            <span className="text-[11px] text-gray-400 font-mono">
              EFF {currentCurrencyMode === '$' ? `$${Math.round(hand.effectiveStack)}` : `${hand.effectiveStackBB} BB`} <span className="text-gray-500">({currentCurrencyMode === '$' ? `${hand.effectiveStackBB} BB` : `$${Math.round(hand.effectiveStack)}`})</span>
            </span>

            {/* Quick Currency Toggle Pill */}
            <div className="flex items-center bg-[#101318] border border-[#262A33] rounded-md p-0.5 ml-1">
              <button
                type="button"
                onClick={() => setCurrentCurrencyMode('BB')}
                className={`px-1.5 py-0.5 rounded text-[10px] font-mono font-bold transition-all ${
                  currentCurrencyMode === 'BB'
                    ? 'bg-orange-500 text-white shadow-sm'
                    : 'text-gray-400 hover:text-white'
                }`}
              >
                BB
              </button>
              <button
                type="button"
                onClick={() => setCurrentCurrencyMode('$')}
                className={`px-1.5 py-0.5 rounded text-[10px] font-mono font-bold transition-all ${
                  currentCurrencyMode === '$'
                    ? 'bg-orange-500 text-white shadow-sm'
                    : 'text-gray-400 hover:text-white'
                }`}
              >
                $
              </button>
            </div>

            <span className="text-gray-500">·</span>
            <span className="text-[11px] text-gray-400">
              {hand.room}
            </span>
          </div>
        </div>

        {/* Center: Collapsible Equity Bar / Drawer */}
        <div className="flex items-center">
          <EquityDrawer
            currentStreet={currentStreet}
            heroEquity={currentHeroEquity}
            streetEquities={streetEquities}
            heroCards={hand.heroCards}
            board={hand.board}
            flop={hand.flop}
            turn={hand.turn}
            river={hand.river}
            hasShowdownCards={Object.keys(hand.showdownCards || {}).length > 0}
            equityMode={equityMode}
            onToggleEquityMode={handleToggleEquityMode}
            selectedVillainLabel={selectedVillain ? formatPlayerLabel(selectedVillain) : 'Villain'}
            activeVillainsCount={activeUnfoldedVillains.length}
            multiwayEquity={currentMultiwayEquity}
            activeVillainOptions={activeVillainOptions}
            onToggleIncludeVillain={handleToggleIncludeVillain}
            onJumpToNarrowVillain={handleJumpToNarrowVillain}
            villainRangeStrings={villainRangeStrings}
            onOpenRangeMatrix={() => setIsMatrixModalOpen(true)}
            fourColorDeck={fourColorDeck}
          />
        </div>

        {/* Right: Net Result & Tags */}
        <div className="flex items-center space-x-3">
          {/* Tags */}
          <div className="flex items-center space-x-1">
            {hand.tags?.slice(0, 2).map(tag => (
              <span key={tag} className="px-2 py-0.5 rounded text-[10px] bg-[#1C202B] text-gray-400">
                {tag}
              </span>
            ))}
            {isAddingTag ? (
              <div className="flex items-center space-x-1">
                <input
                  type="text"
                  placeholder="New tag..."
                  value={newTagInput}
                  onChange={e => setNewTagInput(e.target.value)}
                  onKeyDown={e => e.key === 'Enter' && handleAddTag()}
                  className="w-20 bg-[#161922] border border-primary rounded px-1.5 py-0.5 text-[10px] text-white focus:outline-none"
                  autoFocus
                />
                <button onClick={handleAddTag} className="text-primary text-xs font-bold">✓</button>
              </div>
            ) : (
              <button
                onClick={() => setIsAddingTag(true)}
                className="px-2 py-0.5 rounded text-[10px] bg-[#1C202B] hover:bg-[#252A38] text-gray-400 hover:text-white transition"
              >
                Tag +
              </button>
            )}
          </div>

          {/* Net Result Badge */}
          <div className={`px-3 py-1 rounded-lg font-mono font-black text-xs border ${
            hand.netResultBB >= 0
              ? 'bg-emerald-950/80 text-emerald-400 border-emerald-500/50'
              : 'bg-red-950/80 text-red-400 border-red-500/50'
          }`}>
            {currentCurrencyMode === '$'
              ? `${hand.netResult >= 0 ? `+$${Math.round(hand.netResult)}` : `-$${Math.abs(Math.round(hand.netResult))}`} (${hand.netResultBB >= 0 ? `+${hand.netResultBB.toFixed(1)}` : hand.netResultBB.toFixed(1)} BB)`
              : `${hand.netResultBB >= 0 ? `+${hand.netResultBB.toFixed(1)}` : hand.netResultBB.toFixed(1)} BB (${hand.netResult >= 0 ? `+$${Math.round(hand.netResult)}` : `-$${Math.abs(Math.round(hand.netResult))}`})`
            }
          </div>
        </div>

      </div>

      {/* 3-Column Body */}
      <div className="flex-1 flex overflow-hidden min-h-0 w-full">
        
        {/* Left Column: Action Timeline */}
        <div className="w-64 lg:w-72 shrink-0 h-full overflow-hidden">
          <ReplayerActionTimeline
            actions={displayActions}
            currentActionIndex={currentActionIndex}
            onSelectAction={setCurrentActionIndex}
            currencyMode={currentCurrencyMode}
            bigBlind={hand.bigBlind}
            effectiveStack={hand.effectiveStack}
          />
        </div>

        {/* Center Stage: Poker Table & Playback Controls (Reduced ~10% on each side) */}
        <div className="flex-1 min-w-0 flex flex-col h-full border-r border-[#202533] overflow-hidden">
          <ReplayerTable
            handNumber={hand.handNumber}
            tableSize={hand.tableSize}
            players={hand.players}
            heroSeat={hand.heroSeat}
            heroCards={hand.heroCards}
            board={hand.board}
            actions={displayActions}
            currentActionIndex={currentActionIndex}
            onStepChange={setCurrentActionIndex}
            selectedPlayerId={selectedVillainId}
            onSelectPlayer={(p) => {
              if (!p.isHero) {
                setSelectedVillainId(p.id);
                setActiveRightTab('range');
              }
            }}
            villainStreetRanges={villainStreetRanges}
            currentStreet={currentStreet}
            onOpenRangeMatrixModal={() => setIsMatrixModalOpen(true)}
            onToggleVillainHand={handleToggleVillainHand}
            highlightedHands={hoveredMatrixHandNames}
            highlightedLabel={hoveredBucket?.label || null}
            currencyMode={currentCurrencyMode}
            onToggleCurrency={() => setCurrentCurrencyMode(prev => prev === 'BB' ? '$' : 'BB')}
            bigBlind={hand.bigBlind}
            fourColorDeck={fourColorDeck}
            showdownCards={hand.showdownCards}
            winners={hand.winners}
            showVillainCards={showVillainCards}
            onToggleShowVillainCards={() => setShowVillainCards(prev => !prev)}
            onUpdatePlayerAvatar={handleUpdatePlayerAvatar}
          />
        </div>

        {/* Right Column: Study & Range Workspace (Takes up more real estate ~400px) */}
        <div className="w-80 lg:w-[380px] xl:w-[410px] shrink-0 flex flex-col h-full bg-[#12141A] overflow-hidden">
          
          {/* Right Tabs Header */}
          <div className="flex border-b border-[#202533] bg-[#141720]">
            <button
              onClick={() => setActiveRightTab('range')}
              className={`flex-1 py-3 text-xs font-bold uppercase tracking-wider transition border-b-2 ${
                activeRightTab === 'range'
                  ? 'border-primary text-primary bg-[#181B24]'
                  : 'border-transparent text-gray-400 hover:text-white'
              }`}
            >
              Range & Narrowing
            </button>
            <button
              onClick={() => setActiveRightTab('equity')}
              className={`flex-1 py-3 text-xs font-bold uppercase tracking-wider transition border-b-2 ${
                activeRightTab === 'equity'
                  ? 'border-primary text-primary bg-[#181B24]'
                  : 'border-transparent text-gray-400 hover:text-white'
              }`}
            >
              Equity
            </button>
            <button
              onClick={() => setActiveRightTab('notes')}
              className={`flex-1 py-3 text-xs font-bold uppercase tracking-wider transition border-b-2 ${
                activeRightTab === 'notes'
                  ? 'border-primary text-primary bg-[#181B24]'
                  : 'border-transparent text-gray-400 hover:text-white'
              }`}
            >
              Notes & Tags
            </button>
          </div>

          {/* Right Tab Content */}
          <div className="flex-1 overflow-hidden">
            {activeRightTab === 'range' ? (
              <StreetNarrowingPanel
                currentStreet={currentStreet}
                board={visibleBoard}
                deadCards={deadCards}
                selectedVillain={selectedVillain}
                activeVillains={villains}
                onSelectVillain={(p) => setSelectedVillainId(p.id)}
                villainWeights={activeVillainRange.weights}
                villainBaseWeights={activeVillainRange.baseWeights}
                villainComboWeights={activeVillainRange.comboWeights}
                villainBaseComboWeights={activeVillainRange.baseComboWeights}
                bucketState={activeVillainRange.bucketState}
                onToggleBucket={handleToggleBucket}
                onSetBucketStates={handleSetBucketStates}
                onOpenFullMatrix={() => setIsMatrixModalOpen(true)}
                onHoverBucket={setHoveredBucket}
              />
            ) : activeRightTab === 'equity' ? (
              <div className="p-4 space-y-4 overflow-y-auto h-full text-xs">
                {/* Mode Toggle: Multiway vs HU vs Exact Cards */}
                <div className="bg-[#181B24] p-3.5 rounded-xl border border-[#262B37] space-y-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[10.5px] font-bold uppercase tracking-wider text-gray-400 flex items-center gap-1.5">
                      <Users className="w-3.5 h-3.5 text-primary" />
                      <span>Equity Mode</span>
                    </span>
                    <span className="text-[10px] font-mono text-gray-500">
                      {currentMultiwayEquity.runoutsCount.toLocaleString()} runouts
                    </span>
                  </div>

                  <div className="flex items-center bg-[#0F1117] border border-[#262B37] rounded-lg p-0.5 text-[10.5px] font-bold">
                    {activeUnfoldedVillains.length >= 2 && (
                      <button
                        type="button"
                        onClick={() => handleToggleEquityMode('multiway')}
                        className={`flex-1 py-1.5 px-2 rounded-md transition ${
                          equityMode === 'multiway'
                            ? 'bg-primary text-white shadow-sm'
                            : 'text-gray-400 hover:text-white'
                        }`}
                      >
                        MW (All {activeUnfoldedVillains.length})
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => handleToggleEquityMode('hu')}
                      className={`flex-1 py-1.5 px-2 rounded-md transition truncate ${
                        equityMode === 'hu'
                          ? 'bg-primary text-white shadow-sm'
                          : 'text-gray-400 hover:text-white'
                      }`}
                    >
                      HU vs {selectedVillain ? formatPlayerLabel(selectedVillain) : 'Villain'}
                    </button>
                    {Object.keys(hand.showdownCards || {}).length > 0 && (
                      <button
                        type="button"
                        onClick={() => handleToggleEquityMode('cards')}
                        className={`flex-1 py-1.5 px-2 rounded-md transition ${
                          equityMode === 'cards'
                            ? 'bg-primary text-white shadow-sm'
                            : 'text-gray-400 hover:text-white'
                        }`}
                      >
                        vs Cards
                      </button>
                    )}
                  </div>

                  {/* Headline Hero Equity */}
                  <div className="flex items-end justify-between pt-1">
                    <div>
                      <div className="text-[10px] font-bold uppercase tracking-wider text-gray-400">
                        Hero {currentStreet.toUpperCase()} Equity
                      </div>
                      <div className="text-3xl font-black font-mono text-emerald-400 leading-none mt-1">
                        {currentHeroEquity.toFixed(1)}%
                      </div>
                    </div>
                    <div className="text-right">
                      <div className="flex items-center justify-end space-x-1 mb-1">
                        <CardView card={hand.heroCards[0]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={hand.heroCards[1]} size="xs" fourColorDeck={fourColorDeck} />
                      </div>
                      <span className="text-[10px] font-semibold text-gray-400">
                        {currentMultiwayEquity.isMultiway
                          ? `${currentMultiwayEquity.players.length}-Way Pot`
                          : 'Heads-Up'}
                      </span>
                    </div>
                  </div>
                </div>

                {/* Per-Player Equity Breakdown Bars */}
                <div className="bg-[#181B24] p-3.5 rounded-xl border border-[#262B37] space-y-2.5">
                  <div className="flex items-center justify-between">
                    <span className="text-[10.5px] font-bold uppercase tracking-wider text-gray-400">
                      Player Equities ({currentMultiwayEquity.players.length})
                    </span>
                    <span className="text-[10px] text-gray-500">Live vs narrowed ranges</span>
                  </div>

                  <div className="space-y-2">
                    {currentMultiwayEquity.players.map(pl => (
                      <div key={pl.id} className="space-y-1">
                        <div className="flex items-center justify-between text-[11px]">
                          <div className="flex items-center space-x-2 min-w-0">
                            <span
                              className="w-2.5 h-2.5 rounded-full shrink-0"
                              style={{ backgroundColor: pl.color }}
                            />
                            <span className={`font-bold truncate ${pl.isHero ? 'text-emerald-300' : 'text-white'}`}>
                              {pl.label}
                            </span>
                            {!pl.isHero && (
                              <span className="text-[10px] font-mono text-gray-400 shrink-0">
                                {pl.comboCount}c
                              </span>
                            )}
                          </div>
                          <div className="flex items-center space-x-2 shrink-0">
                            <span className="font-mono font-extrabold text-white">
                              {pl.equity.toFixed(1)}%
                            </span>
                            {!pl.isHero && (
                              <button
                                type="button"
                                onClick={() => handleJumpToNarrowVillain(pl.id)}
                                title={`Narrow ${pl.label}'s range`}
                                className="inline-flex items-center space-x-0.5 px-1.5 py-0.5 rounded bg-[#10131A] hover:bg-primary/20 text-[10px] font-bold text-gray-400 hover:text-primary border border-[#262B37] hover:border-primary/40 transition"
                              >
                                <Sliders className="w-2.5 h-2.5" />
                                <span>Narrow</span>
                              </button>
                            )}
                          </div>
                        </div>
                        <div className="w-full h-2 rounded-full bg-[#0F1117] overflow-hidden border border-[#232836]">
                          <div
                            className="h-full rounded-full transition-all duration-300"
                            style={{
                              width: `${Math.min(100, Math.max(0, pl.equity))}%`,
                              backgroundColor: pl.color
                            }}
                          />
                        </div>
                      </div>
                    ))}
                  </div>
                </div>

                {/* Include / Exclude Villains in Multiway Calc */}
                {activeVillainOptions.length >= 2 && equityMode === 'multiway' && (
                  <div className="bg-[#181B24] p-3.5 rounded-xl border border-[#262B37] space-y-2">
                    <div className="flex items-center justify-between">
                      <span className="text-[10.5px] font-bold uppercase tracking-wider text-gray-400">
                        Active Opponents in Calc
                      </span>
                      <span className="text-[10px] text-gray-500">Toggle to include/exclude</span>
                    </div>
                    <div className="flex flex-wrap gap-1.5">
                      {activeVillainOptions.map(v => (
                        <button
                          key={v.id}
                          type="button"
                          onClick={() => handleToggleIncludeVillain(v.id)}
                          className={`inline-flex items-center space-x-1.5 px-2 py-1 rounded-lg border text-[11px] font-bold transition ${
                            v.included
                              ? 'bg-[#11151F] border-[#30384D] text-white'
                              : 'bg-[#0F1117] border-[#202430] text-gray-500 opacity-60'
                          }`}
                        >
                          {v.included ? (
                            <CheckSquare className="w-3.5 h-3.5" style={{ color: v.color }} />
                          ) : (
                            <Square className="w-3.5 h-3.5 text-gray-500" />
                          )}
                          <span>{v.label}</span>
                          <span className="text-[10px] font-mono text-gray-400">({v.comboCount}c)</span>
                        </button>
                      ))}
                    </div>
                  </div>
                )}

                {/* Street Progression */}
                <div className="bg-[#181B24] p-3.5 rounded-xl border border-[#262B37] space-y-2">
                  <span className="text-[10.5px] font-bold uppercase tracking-wider text-gray-400">
                    Street Progression
                  </span>
                  <div className="space-y-1 font-mono">
                    {(['preflop', 'flop', 'turn', 'river'] as Street[]).map((st, idx) => {
                      const isCurrent = st === currentStreet;
                      return (
                        <div
                          key={st}
                          className={`flex justify-between py-1.5 px-2 rounded-md ${
                            isCurrent
                              ? 'bg-primary/15 border border-primary/30 text-primary'
                              : idx < 3
                              ? 'border-b border-[#232836]'
                              : ''
                          }`}
                        >
                          <span className={isCurrent ? 'font-bold capitalize' : 'text-gray-400 capitalize'}>
                            {st}:
                          </span>
                          <span className={`font-bold ${isCurrent ? 'text-primary' : 'text-white'}`}>
                            {streetEquities[st].toFixed(1)}%
                          </span>
                        </div>
                      );
                    })}
                  </div>
                </div>
              </div>
            ) : (
              <div className="p-4 space-y-4 overflow-y-auto h-full text-xs">
                <div>
                  <label className="text-[11px] font-bold uppercase text-gray-400 block mb-2">
                    Hand Analysis Notes
                  </label>
                  <textarea
                    rows={6}
                    value={handNotes}
                    onChange={e => setHandNotes(e.target.value)}
                    placeholder="Enter thoughts, strategic takeaways, or leaks identified in this hand..."
                    className="w-full bg-[#181B24] border border-[#282E3D] rounded-xl p-3 text-xs text-white placeholder-gray-500 focus:outline-none focus:border-primary resize-none"
                  />
                  <button
                    onClick={handleSaveNotes}
                    className="mt-2 w-full py-2 bg-primary hover:bg-primary-hover text-white font-bold rounded-lg transition"
                  >
                    Save Notes
                  </button>
                </div>

                <div className="pt-2 border-t border-[#222631]">
                  <span className="text-[11px] font-bold uppercase text-gray-400 block mb-2">Hand Tags</span>
                  <div className="flex flex-wrap gap-1.5">
                    {hand.tags?.map(t => (
                      <span key={t} className="px-2 py-1 rounded bg-[#1C202C] text-gray-300 text-xs">
                        {t}
                      </span>
                    ))}
                  </div>
                </div>
              </div>
            )}
          </div>

        </div>

      </div>

      {/* 13x13 Range Matrix Modal */}
      <RangeMatrixModal
        isOpen={isMatrixModalOpen}
        onClose={() => setIsMatrixModalOpen(false)}
        playerName={selectedVillain ? formatPlayerLabel(selectedVillain) : 'Villain'}
        playerPosition={selectedVillain?.position || 'BTN'}
        initialWeights={activeVillainRange.weights}
        initialActionTypes={activeVillainRange.actionTypes}
        initialNotes={activeVillainRange.notes}
        deadCards={deadCards}
        onSaveRange={handleSaveRangeFromMatrix}
        customPresets={customPresets}
        onSaveCustomPreset={onSaveCustomPreset}
      />

    </div>
  );
};
