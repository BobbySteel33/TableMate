import React, { useState } from 'react';
import { Card, Street } from '../types/poker';
import { MultiwayEquityResult } from '../utils/equityEngine';
import { CardView } from './CardView';
import { ChevronDown, ChevronUp, Users, Sliders, CheckSquare, Square } from 'lucide-react';

export interface StreetEquityData {
  preflop: number;
  flop: number;
  turn: number;
  river: number;
}

export type EquityCalcMode = 'multiway' | 'hu' | 'cards';

export interface ActiveVillainEquityOption {
  id: string;
  label: string;
  position: string;
  color: string;
  comboCount: number;
  included: boolean;
}

interface EquityDrawerProps {
  currentStreet: Street;
  heroEquity: number;
  streetEquities: StreetEquityData;
  heroCards: [Card, Card];
  board: Card[];
  flop: [Card, Card, Card] | null;
  turn: Card | null;
  river: Card | null;
  hasShowdownCards: boolean;
  equityMode: EquityCalcMode;
  onToggleEquityMode: (mode: EquityCalcMode) => void;
  selectedVillainLabel: string;
  activeVillainsCount: number;
  multiwayEquity: MultiwayEquityResult;
  activeVillainOptions: ActiveVillainEquityOption[];
  onToggleIncludeVillain: (villainId: string) => void;
  onJumpToNarrowVillain: (villainId: string) => void;
  villainRangeStrings: Record<Street, string>;
  onOpenRangeMatrix?: (street: Street) => void;
  fourColorDeck?: boolean;
}

export const EquityDrawer: React.FC<EquityDrawerProps> = ({
  currentStreet,
  heroEquity,
  streetEquities,
  flop,
  turn,
  river,
  hasShowdownCards,
  equityMode,
  onToggleEquityMode,
  selectedVillainLabel,
  activeVillainsCount,
  multiwayEquity,
  activeVillainOptions,
  onToggleIncludeVillain,
  onJumpToNarrowVillain,
  villainRangeStrings,
  fourColorDeck = true
}) => {
  const [isOpen, setIsOpen] = useState(false);

  const streetUpper = currentStreet.toUpperCase();
  const includedCount = activeVillainOptions.filter(v => v.included).length;
  const isActuallyMultiway = equityMode === 'multiway' && includedCount >= 2;

  // SVG Chart points
  const points = [
    { street: 'Preflop', val: streetEquities.preflop, x: 50 },
    { street: 'Flop', val: streetEquities.flop, x: 150 },
    { street: 'Turn', val: streetEquities.turn, x: 250 },
    { street: 'River', val: streetEquities.river, x: 350 }
  ];

  const getY = (val: number) => {
    const clamped = Math.max(0, Math.min(100, val));
    return 135 - (clamped / 100) * 110;
  };

  const pathD = points.reduce((acc, pt, idx) => {
    const y = getY(pt.val);
    return idx === 0 ? `M ${pt.x} ${y}` : `${acc} L ${pt.x} ${y}`;
  }, '');

  const modeSummaryText =
    equityMode === 'cards'
      ? `vs ${selectedVillainLabel} cards`
      : isActuallyMultiway
      ? `MW (vs ${includedCount} ranges)`
      : `vs ${selectedVillainLabel} range`;

  return (
    <div className="relative">
      {/* Collapsed Top Bar Button */}
      <button
        onClick={() => setIsOpen(prev => !prev)}
        className="flex items-center space-x-2.5 px-3.5 py-1.5 bg-[#14171E] hover:bg-[#1B202A] border border-primary/70 hover:border-primary rounded-lg transition-all shadow-md group"
      >
        <div className="flex items-center space-x-1.5 text-xs font-bold uppercase tracking-wider text-gray-300">
          <span className="text-primary font-mono">{streetUpper}</span>
          <span className="text-gray-500">·</span>
          <span>You</span>
          <span className="text-primary font-mono text-sm font-extrabold">{heroEquity.toFixed(0)}%</span>
          <span className="text-gray-500">·</span>
          {isActuallyMultiway && (
            <span className="px-1.5 py-0.5 rounded bg-indigo-500/20 text-indigo-300 border border-indigo-500/40 text-[9.5px] font-black">
              MW
            </span>
          )}
          <span className="text-gray-400 font-normal normal-case">{modeSummaryText}</span>
        </div>

        <span className="flex items-center space-x-1 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider bg-primary/20 text-primary border border-primary/40 rounded transition group-hover:bg-primary group-hover:text-white">
          <span>{isOpen ? 'CLOSE' : 'OPEN'}</span>
          {isOpen ? <ChevronUp className="w-3 h-3" /> : <ChevronDown className="w-3 h-3" />}
        </span>
      </button>

      {/* Expanded Drawer Popover */}
      {isOpen && (
        <div className="absolute top-12 left-1/2 -translate-x-1/2 w-[450px] max-w-[92vw] max-h-[85vh] bg-[#12141A] border-2 border-primary/50 rounded-xl shadow-2xl z-50 flex flex-col overflow-hidden text-gray-200 animate-in fade-in zoom-in-95 duration-150">
          {/* Header */}
          <div className="flex items-center justify-between px-4 py-3 bg-[#171A22] border-b border-[#252A36]">
            <div className="flex items-center space-x-2">
              <span className="text-xs font-bold uppercase tracking-wider text-primary">
                {isActuallyMultiway ? 'Multiway Equity' : 'Equity Analysis'}
              </span>
              <span className="text-xs font-mono font-extrabold text-white">
                {streetUpper} · {heroEquity.toFixed(1)}%
              </span>
            </div>

            <button
              onClick={() => setIsOpen(false)}
              className="text-xs font-bold uppercase tracking-wider text-primary hover:text-white bg-primary/20 hover:bg-primary px-2.5 py-1 rounded transition"
            >
              CLOSE ▲
            </button>
          </div>

          <div className="p-4 overflow-y-auto space-y-4">
            {/* 3-Way Mode Switcher: Multiway (All N) | HU vs Selected | vs Cards */}
            <div className="grid grid-cols-3 gap-1.5">
              <button
                onClick={() => onToggleEquityMode('multiway')}
                disabled={activeVillainsCount < 2}
                title={
                  activeVillainsCount < 2
                    ? 'Multiway mode activates when 2+ opponents are still in the pot'
                    : `Simultaneous Monte Carlo equity against all ${activeVillainsCount} active villains`
                }
                className={`py-1.5 px-2 text-[11px] font-bold rounded-lg border transition flex items-center justify-center space-x-1 ${
                  equityMode === 'multiway'
                    ? 'bg-indigo-600 border-indigo-400 text-white shadow-md'
                    : 'bg-[#181B24] border-[#2B303E] text-gray-400 hover:text-white disabled:opacity-35 disabled:cursor-not-allowed'
                }`}
              >
                <Users className="w-3 h-3 shrink-0" />
                <span className="truncate">MW (All {activeVillainsCount})</span>
              </button>

              <button
                onClick={() => onToggleEquityMode('hu')}
                className={`py-1.5 px-2 text-[11px] font-bold rounded-lg border transition truncate ${
                  equityMode === 'hu'
                    ? 'bg-primary border-primary text-white shadow-md'
                    : 'bg-[#181B24] border-[#2B303E] text-gray-400 hover:text-white'
                }`}
              >
                HU vs {selectedVillainLabel}
              </button>

              <button
                onClick={() => {
                  if (hasShowdownCards) onToggleEquityMode('cards');
                }}
                disabled={!hasShowdownCards}
                title={!hasShowdownCards ? 'No showdown cards recorded in hand history' : ''}
                className={`py-1.5 px-2 text-[11px] font-bold rounded-lg border transition truncate ${
                  equityMode === 'cards'
                    ? 'bg-primary border-primary text-white shadow-md'
                    : 'bg-[#181B24] border-[#2B303E] text-gray-400 hover:text-white disabled:opacity-35 disabled:cursor-not-allowed'
                }`}
              >
                vs Cards
              </button>
            </div>

            {/* Subtitle note */}
            <p className="text-[11px] text-gray-400 italic">
              {equityMode === 'cards'
                ? 'Exact equity vs recorded showdown cards.'
                : isActuallyMultiway
                ? `Simultaneous Monte Carlo (${multiwayEquity.runoutsCount.toLocaleString()} runouts) with full card-removal across Hero, board & all ${includedCount} villains.`
                : 'Combinatorial range equity accounting for dead-card removal.'}
            </p>

            {/* Per-Player Equity Bars (Hero + Active Villains) */}
            <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3 space-y-2.5">
              <div className="flex items-center justify-between text-[10.5px] font-bold uppercase tracking-wider text-gray-400">
                <span>Pot Share Breakdown ({streetUpper})</span>
                <span className="font-mono text-gray-500">
                  {multiwayEquity.players.length} players
                </span>
              </div>

              <div className="space-y-2">
                {multiwayEquity.players.map(pl => (
                  <div key={pl.id} className="space-y-1">
                    <div className="flex items-center justify-between text-xs">
                      <div className="flex items-center space-x-2 min-w-0">
                        <span
                          className="w-2.5 h-2.5 rounded-full shrink-0"
                          style={{ backgroundColor: pl.color }}
                        />
                        <span className={`font-bold truncate ${pl.isHero ? 'text-white' : 'text-gray-200'}`}>
                          {pl.label}
                        </span>
                        {!pl.isHero && (
                          <span className="text-[10px] font-mono text-gray-500 shrink-0">
                            ({pl.comboCount} combos)
                          </span>
                        )}
                      </div>
                      <div className="flex items-center space-x-2 shrink-0">
                        <span
                          className="font-mono font-extrabold text-xs"
                          style={{ color: pl.isHero ? '#10B981' : pl.color }}
                        >
                          {pl.equity.toFixed(1)}%
                        </span>
                        {!pl.isHero && (
                          <button
                            type="button"
                            onClick={() => {
                              onJumpToNarrowVillain(pl.id);
                              setIsOpen(false);
                            }}
                            title={`Jump to narrow ${pl.label}'s range`}
                            className="inline-flex items-center space-x-0.5 px-1.5 py-0.5 rounded bg-[#202534] hover:bg-primary text-[9.5px] font-bold text-gray-300 hover:text-white transition"
                          >
                            <Sliders className="w-2.5 h-2.5" />
                            <span>Narrow</span>
                          </button>
                        )}
                      </div>
                    </div>
                    <div className="h-2 w-full bg-[#0E1016] rounded-full overflow-hidden">
                      <div
                        className="h-full rounded-full transition-all duration-300"
                        style={{
                          width: `${Math.max(1, Math.min(100, pl.equity))}%`,
                          backgroundColor: pl.isHero ? '#10B981' : pl.color
                        }}
                      />
                    </div>
                  </div>
                ))}
              </div>

              {/* Include / Exclude Opponents Checkboxes in Multiway Mode */}
              {equityMode === 'multiway' && activeVillainOptions.length >= 2 && (
                <div className="pt-2 border-t border-[#232836] space-y-1.5">
                  <span className="text-[10px] font-bold uppercase tracking-wider text-gray-500 block">
                    Include Opponents in Multiway Calc
                  </span>
                  <div className="flex flex-wrap gap-1.5">
                    {activeVillainOptions.map(v => (
                      <button
                        key={v.id}
                        type="button"
                        onClick={() => onToggleIncludeVillain(v.id)}
                        className={`inline-flex items-center space-x-1.5 px-2 py-1 rounded-lg border text-[11px] font-bold transition ${
                          v.included
                            ? 'bg-[#1D2230] text-white'
                            : 'bg-[#11131A] border-[#232836] text-gray-500 opacity-65 hover:opacity-100'
                        }`}
                        style={v.included ? { borderColor: `${v.color}88` } : undefined}
                      >
                        {v.included ? (
                          <CheckSquare className="w-3.5 h-3.5 shrink-0" style={{ color: v.color }} />
                        ) : (
                          <Square className="w-3.5 h-3.5 shrink-0 text-gray-500" />
                        )}
                        <span>{v.label}</span>
                        <span className="text-[9.5px] font-mono text-gray-400">({v.comboCount})</span>
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>

            {/* Equity Progression Line Chart */}
            <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3">
              <div className="flex justify-between items-center mb-1 text-[11px] font-bold text-gray-400 uppercase tracking-wider">
                <span>Hero Equity Progression</span>
                <span className="text-primary font-mono">{streetEquities.river.toFixed(1)}% at River</span>
              </div>

              <div className="relative w-full h-36">
                <svg className="w-full h-full" viewBox="0 0 400 160">
                  <line x1="40" y1="25" x2="380" y2="25" stroke="#262B37" strokeDasharray="3 3" />
                  <text x="15" y="29" fill="#6B7280" fontSize="10" fontFamily="sans-serif">100%</text>

                  <line x1="40" y1="80" x2="380" y2="80" stroke="#262B37" strokeDasharray="3 3" />
                  <text x="20" y="84" fill="#6B7280" fontSize="10" fontFamily="sans-serif">50%</text>

                  <line x1="40" y1="135" x2="380" y2="135" stroke="#262B37" />
                  <text x="25" y="139" fill="#6B7280" fontSize="10" fontFamily="sans-serif">0%</text>

                  <path
                    d={pathD}
                    fill="none"
                    stroke="#F97316"
                    strokeWidth="3"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />

                  {points.map(pt => {
                    const y = getY(pt.val);
                    const isCurrent = pt.street.toLowerCase() === currentStreet;

                    return (
                      <g key={pt.street}>
                        <text
                          x={pt.x}
                          y={y - 10}
                          textAnchor="middle"
                          fill="#FFFFFF"
                          fontSize="11"
                          fontWeight="bold"
                          fontFamily="monospace"
                        >
                          {pt.val.toFixed(1)}%
                        </text>

                        <circle
                          cx={pt.x}
                          cy={y}
                          r={isCurrent ? 6 : 4.5}
                          fill={isCurrent ? '#F97316' : '#FFFFFF'}
                          stroke="#F97316"
                          strokeWidth="2.5"
                        />

                        <text
                          x={pt.x}
                          y="152"
                          textAnchor="middle"
                          fill={isCurrent ? '#F97316' : '#9CA3AF'}
                          fontSize="10"
                          fontWeight={isCurrent ? 'bold' : 'normal'}
                          fontFamily="sans-serif"
                        >
                          {pt.street}
                        </text>
                      </g>
                    );
                  })}
                </svg>
              </div>
            </div>

            {/* Per-Street Breakdown Cards */}
            <div className="space-y-2.5">
              <span className="text-[11px] font-bold text-gray-400 uppercase tracking-wider block">
                Street Breakdown Cards
              </span>

              {/* PREFLOP */}
              <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3 space-y-1.5">
                <div className="flex justify-between items-center">
                  <span className="text-xs font-bold text-gray-300 uppercase tracking-wider">PREFLOP</span>
                  <span className="text-sm font-mono font-extrabold text-primary">
                    {streetEquities.preflop.toFixed(1)}%
                  </span>
                </div>
                <div className="bg-[#111319] border border-[#202430] p-2 rounded-lg text-[11px] font-mono text-gray-300 break-words">
                  {villainRangeStrings.preflop || 'Assigned preflop range(s)'}
                </div>
              </div>

              {/* FLOP */}
              {flop && (
                <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3 space-y-1.5">
                  <div className="flex justify-between items-center">
                    <div className="flex items-center space-x-2">
                      <span className="text-xs font-bold text-gray-300 uppercase tracking-wider">FLOP</span>
                      <div className="flex space-x-1">
                        <CardView card={flop[0]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[1]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[2]} size="xs" fourColorDeck={fourColorDeck} />
                      </div>
                    </div>
                    <span className="text-sm font-mono font-extrabold text-primary">
                      {streetEquities.flop.toFixed(1)}%
                    </span>
                  </div>
                  <div className="bg-[#111319] border border-[#202430] p-2 rounded-lg text-[11px] font-mono text-gray-300 break-words">
                    {villainRangeStrings.flop || 'Flop continuing range(s)'}
                  </div>
                </div>
              )}

              {/* TURN */}
              {turn && flop && (
                <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3 space-y-1.5">
                  <div className="flex justify-between items-center">
                    <div className="flex items-center space-x-2">
                      <span className="text-xs font-bold text-gray-300 uppercase tracking-wider">TURN</span>
                      <div className="flex space-x-1">
                        <CardView card={flop[0]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[1]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[2]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={turn} size="xs" fourColorDeck={fourColorDeck} />
                      </div>
                    </div>
                    <span className="text-sm font-mono font-extrabold text-primary">
                      {streetEquities.turn.toFixed(1)}%
                    </span>
                  </div>
                  <div className="bg-[#111319] border border-[#202430] p-2 rounded-lg text-[11px] font-mono text-gray-300 break-words">
                    {villainRangeStrings.turn || 'Turn continuing range(s)'}
                  </div>
                </div>
              )}

              {/* RIVER */}
              {river && flop && turn && (
                <div className="bg-[#161821] border border-[#262B37] rounded-xl p-3 space-y-1.5">
                  <div className="flex justify-between items-center">
                    <div className="flex items-center space-x-2">
                      <span className="text-xs font-bold text-gray-300 uppercase tracking-wider">RIVER</span>
                      <div className="flex space-x-1">
                        <CardView card={flop[0]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[1]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={flop[2]} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={turn} size="xs" fourColorDeck={fourColorDeck} />
                        <CardView card={river} size="xs" fourColorDeck={fourColorDeck} />
                      </div>
                    </div>
                    <span className="text-sm font-mono font-extrabold text-primary">
                      {streetEquities.river.toFixed(1)}%
                    </span>
                  </div>
                  <div className="bg-[#111319] border border-[#202430] p-2 rounded-lg text-[11px] font-mono text-gray-300 break-words">
                    {villainRangeStrings.river || 'River continuing range(s)'}
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
