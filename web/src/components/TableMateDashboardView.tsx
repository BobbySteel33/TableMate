import React, { useMemo, useState } from 'react';
import { HandRecord, Session } from '../types/poker';
import {
  downloadHandsCSV,
  downloadSessionsCSV,
  isHandMissingDetails
} from '../utils/supabaseTableMateSync';
import {
  RefreshCw,
  Download,
  TrendingUp,
  TrendingDown,
  Clock,
  DollarSign,
  Layers,
  Activity,
  Brain,
  MapPin,
  Library,
  Mic,
  ChevronRight,
  Search,
  CheckCircle2,
  AlertCircle,
  Sparkles,
  Calendar,
  FilePlus2,
  X,
  Radio,
  ShieldCheck
} from 'lucide-react';
import { SupabaseAuthSession } from '../utils/supabaseAuth';

interface TableMateDashboardViewProps {
  sessions: Session[];
  hands: HandRecord[];
  authSession: SupabaseAuthSession | null;
  isSyncing: boolean;
  lastSyncedAt: string | null;
  syncError: string | null;
  onSyncNow: () => void;
  onOpenAuthModal: () => void;
  onStartLiveSession: () => void;
  onOpenSessionInLibrary: (sessionId: string) => void;
  onOpenLibrary: () => void;
  onSelectHand: (hand: HandRecord) => void;
  onFillHandDetails: (hand: HandRecord) => void;
  onOpenVoiceHand?: () => void;
}

function formatMoney(val: number, showSign = false): string {
  const abs = Math.abs(val);
  const formatted = abs.toLocaleString('en-US', {
    minimumFractionDigits: abs % 1 === 0 ? 0 : 2,
    maximumFractionDigits: 2
  });
  if (val < 0) return `-$${formatted}`;
  if (showSign && val > 0) return `+$${formatted}`;
  return `$${formatted}`;
}

function formatDuration(mins?: number): string {
  if (!mins || mins <= 0) return '—';
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  if (h === 0) return `${m}m`;
  if (m === 0) return `${h}h`;
  return `${h}h ${m}m`;
}

function formatTimeRange(createdAt?: string, endedAt?: string | null): string {
  if (!createdAt) return '—';
  const start = new Date(createdAt);
  if (Number.isNaN(start.getTime())) return '—';
  const startStr = start.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  if (!endedAt) return `${startStr} – Live`;
  const end = new Date(endedAt);
  if (Number.isNaN(end.getTime())) return startStr;
  const endStr = end.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  return `${startStr} – ${endStr}`;
}

export const TableMateDashboardView: React.FC<TableMateDashboardViewProps> = ({
  sessions,
  hands,
  authSession,
  isSyncing,
  lastSyncedAt,
  syncError,
  onSyncNow,
  onOpenAuthModal,
  onStartLiveSession,
  onOpenSessionInLibrary,
  onOpenLibrary,
  onSelectHand,
  onFillHandDetails,
  onOpenVoiceHand
}) => {
  const [venueFilter, setVenueFilter] = useState<string>('ALL');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [selectedSessionId, setSelectedSessionId] = useState<string | null>(null);

  // Focus on Table Mate live synced sessions for bankroll & live stats
  const tmSessions = useMemo(
    () =>
      sessions
        .filter(s => s.source === 'tablemate' || s.id.startsWith('tm_session_'))
        .sort((a, b) => new Date(b.createdAt || b.date).getTime() - new Date(a.createdAt || a.date).getTime()),
    [sessions]
  );

  const tmHands = useMemo(
    () =>
      hands.filter(
        h =>
          h.id.startsWith('tm_') ||
          h.sessionId.startsWith('tm_session_') ||
          h.tags?.includes('Table Mate')
      ),
    [hands]
  );

  const uniqueVenues = useMemo(() => {
    const set = new Set<string>();
    tmSessions.forEach(s => {
      if (s.room) set.add(s.room);
    });
    return Array.from(set).sort();
  }, [tmSessions]);

  const filteredSessions = useMemo(() => {
    return tmSessions.filter(s => {
      if (venueFilter !== 'ALL' && s.room !== venueFilter) return false;
      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase();
        const hit =
          s.room.toLowerCase().includes(q) ||
          s.stakes.toLowerCase().includes(q) ||
          s.date.toLowerCase().includes(q);
        if (!hit) return false;
      }
      return true;
    });
  }, [tmSessions, venueFilter, searchQuery]);

  const filteredSessionIds = useMemo(() => new Set(filteredSessions.map(s => s.id)), [filteredSessions]);

  const filteredHands = useMemo(
    () => tmHands.filter(h => filteredSessionIds.has(h.sessionId)),
    [tmHands, filteredSessionIds]
  );

  // Core KPI metrics
  const metrics = useMemo(() => {
    let totalBuyIn = 0;
    let totalCashOut = 0;
    let totalNetUSD = 0;
    let totalMinutes = 0;
    let estTotalHandsDealt = 0;
    let vpipHands = 0;
    let pfrHands = 0;
    let wonCount = 0;
    let whiffedCount = 0;
    let lostPostflopCount = 0;
    let wonPreflopCount = 0;
    let winningSessions = 0;

    for (const s of filteredSessions) {
      totalBuyIn += s.buyIn || 0;
      totalCashOut += s.cashOut || 0;
      totalNetUSD += s.netResultUSD || 0;
      if ((s.netResultUSD || 0) > 0) winningSessions += 1;

      const mins = s.durationMinutes || 0;
      totalMinutes += mins;

      const sessionVpip = s.vpipHandsCount ?? s.handCount;
      if (sessionVpip > 0) {
        const dealt =
          s.manualHandsDealt && s.manualHandsDealt > 0
            ? s.manualHandsDealt
            : Math.max(s.handCount, Math.round((mins / 60) * (s.handsPerHour || 30)));
        estTotalHandsDealt += dealt;
      }

      vpipHands += sessionVpip;
      pfrHands += s.pfrHandsCount ?? 0;
      wonCount += s.wonHandsCount ?? 0;
      whiffedCount += s.whiffedHandsCount ?? 0;
      lostPostflopCount += s.lostHandsCount ?? 0;
      wonPreflopCount += s.wonPreflopCount ?? 0;
    }

    const totalHours = totalMinutes / 60;
    const hourlyRate = totalHours >= 0.1 ? totalNetUSD / totalHours : 0;
    const vpipPct = estTotalHandsDealt > 0 ? Math.min(100, (vpipHands / estTotalHandsDealt) * 100) : 0;
    const pfrPct = estTotalHandsDealt > 0 ? Math.min(100, (pfrHands / estTotalHandsDealt) * 100) : 0;
    // User rule: Whiffed is counted as a loss in overall win rate
    const totalResolved = wonCount + whiffedCount + lostPostflopCount;
    const winPct = totalResolved > 0 ? (wonCount / totalResolved) * 100 : 0;
    const whiffPct = totalResolved > 0 ? (whiffedCount / totalResolved) * 100 : 0;

    return {
      totalBuyIn,
      totalCashOut,
      totalNetUSD,
      totalMinutes,
      totalHours,
      hourlyRate,
      estTotalHandsDealt,
      vpipHands,
      pfrHands,
      vpipPct,
      pfrPct,
      wonCount,
      whiffedCount,
      lostPostflopCount,
      wonPreflopCount,
      totalResolved,
      winPct,
      whiffPct,
      winningSessions
    };
  }, [filteredSessions]);

  // Cumulative bankroll curve (chronological)
  const profitCurve = useMemo(() => {
    const chrono = [...filteredSessions].reverse();
    let running = 0;
    const points = [{ label: 'Start', value: 0, net: 0, venue: '' }];
    for (const s of chrono) {
      running += s.netResultUSD || 0;
      points.push({
        label: s.date.slice(5),
        value: Math.round(running * 100) / 100,
        net: s.netResultUSD || 0,
        venue: s.room
      });
    }
    return points;
  }, [filteredSessions]);

  // Positional breakdown from filtered Table Mate hands
  const positionStats = useMemo(() => {
    const order = ['UTG', 'UTG+1', 'LJ', 'HJ', 'CO', 'BTN', 'SB', 'BB'];
    const map: Record<string, { pos: string; total: number; pfr: number; won: number; whiffed: number; lost: number }> = {};
    for (const h of filteredHands) {
      const pos = h.heroPosition || 'CO';
      if (!map[pos]) map[pos] = { pos, total: 0, pfr: 0, won: 0, whiffed: 0, lost: 0 };
      map[pos].total += 1;
      if (h.pfr) map[pos].pfr += 1;
      const isWhiffed = h.tags?.includes('Whiffed');
      if (h.won) map[pos].won += 1;
      else if (isWhiffed) map[pos].whiffed += 1;
      else map[pos].lost += 1;
    }
    return Object.values(map).sort((a, b) => {
      const ia = order.indexOf(a.pos);
      const ib = order.indexOf(b.pos);
      return (ia === -1 ? 99 : ia) - (ib === -1 ? 99 : ib);
    });
  }, [filteredHands]);

  // Mood check-in breakdown
  const moodStats = useMemo(() => {
    const counts: Record<string, number> = {};
    let total = 0;
    for (const s of filteredSessions) {
      for (const ci of s.checkIns || []) {
        const state = (ci.mentalState || 'Unspecified').trim();
        counts[state] = (counts[state] || 0) + 1;
        total += 1;
      }
    }
    const sorted = Object.entries(counts)
      .map(([mood, count]) => ({ mood, count, pct: total > 0 ? Math.round((count / total) * 100) : 0 }))
      .sort((a, b) => b.count - a.count);
    return { total, items: sorted };
  }, [filteredSessions]);

  // Venue breakdown
  const venueStats = useMemo(() => {
    const map: Record<string, { venue: string; sessions: number; minutes: number; net: number; hands: number }> = {};
    for (const s of filteredSessions) {
      const v = s.room || 'Live Poker';
      if (!map[v]) map[v] = { venue: v, sessions: 0, minutes: 0, net: 0, hands: 0 };
      map[v].sessions += 1;
      map[v].minutes += s.durationMinutes || 0;
      map[v].net += s.netResultUSD || 0;
      map[v].hands += s.handCount || 0;
    }
    return Object.values(map).sort((a, b) => b.net - a.net);
  }, [filteredSessions]);

  // SVG chart geometry
  const chartSvg = useMemo(() => {
    if (profitCurve.length < 2) return null;
    const width = 680;
    const height = 140;
    const padX = 14;
    const padY = 16;
    const vals = profitCurve.map(p => p.value);
    const minV = Math.min(0, ...vals);
    const maxV = Math.max(0, ...vals);
    const range = maxV - minV || 100;

    const coords = profitCurve.map((p, idx) => {
      const x = padX + (idx / (profitCurve.length - 1)) * (width - padX * 2);
      const y = height - padY - ((p.value - minV) / range) * (height - padY * 2);
      return { x, y, ...p };
    });

    const zeroY = height - padY - ((0 - minV) / range) * (height - padY * 2);
    const linePath = coords.map((c, i) => `${i === 0 ? 'M' : 'L'} ${c.x.toFixed(1)} ${c.y.toFixed(1)}`).join(' ');
    const areaPath = `${linePath} L ${coords[coords.length - 1].x.toFixed(1)} ${zeroY.toFixed(1)} L ${coords[0].x.toFixed(1)} ${zeroY.toFixed(1)} Z`;
    const isPositive = profitCurve[profitCurve.length - 1].value >= 0;

    return { width, height, coords, zeroY, linePath, areaPath, isPositive };
  }, [profitCurve]);

  const selectedSession = useMemo(
    () => (selectedSessionId ? tmSessions.find(s => s.id === selectedSessionId) || null : null),
    [tmSessions, selectedSessionId]
  );

  const displayedHands = useMemo(() => {
    if (selectedSession) {
      return tmHands.filter(h => h.sessionId === selectedSession.id);
    }
    return filteredHands.slice(0, 8);
  }, [selectedSession, tmHands, filteredHands]);

  return (
    <div className="flex-1 flex flex-col h-full overflow-y-auto bg-[#0D0E11] text-gray-200">
      {/* Top Command Header */}
      <header className="sticky top-0 z-20 px-4 sm:px-6 py-3.5 bg-[#0F1117]/95 backdrop-blur border-b border-[#1D212D] flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center space-x-3">
          <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-primary via-orange-600 to-amber-700 flex items-center justify-center shadow-lg shadow-orange-950/50 shrink-0">
            <Activity className="w-5 h-5 text-white" />
          </div>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="text-sm sm:text-base font-extrabold tracking-tight text-white">Table Mate Hand Analyzer / Database</h1>
              <button
                type="button"
                onClick={onOpenAuthModal}
                className={`text-[10px] font-bold uppercase tracking-wider px-2 py-0.5 rounded-full border transition ${
                  authSession
                    ? 'bg-emerald-500/15 text-emerald-400 border-emerald-500/30 hover:bg-emerald-500/25'
                    : 'bg-[#1A1E2B] text-gray-300 border-[#2D3448] hover:text-white'
                }`}
              >
                {authSession ? `Private Cloud · ${authSession.user.email.split('@')[0]}` : 'Local Mode · Sign In'}
              </button>
            </div>
            <p className="text-xs text-gray-400">
              {tmSessions.length} live sessions • {tmHands.length} live hands •{' '}
              {authSession
                ? lastSyncedAt
                  ? `Synced ${new Date(lastSyncedAt).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`
                  : isSyncing
                  ? 'Syncing private cloud...'
                  : 'Private cloud ready'
                : 'Saved privately on this device'}
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            onClick={onStartLiveSession}
            className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white shadow-lg shadow-emerald-950/40 transition"
          >
            <Radio className="w-3.5 h-3.5" />
            <span>Live Session</span>
          </button>

          {authSession ? (
            <button
              onClick={onSyncNow}
              disabled={isSyncing}
              className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-[#181C26] hover:bg-[#222838] border border-[#2B3245] text-xs font-bold text-white transition disabled:opacity-60"
            >
              <RefreshCw className={`w-3.5 h-3.5 text-emerald-400 ${isSyncing ? 'animate-spin' : ''}`} />
              <span>{isSyncing ? 'Syncing...' : 'Sync Cloud'}</span>
            </button>
          ) : (
            <button
              onClick={onOpenAuthModal}
              className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-[#181C26] hover:bg-[#222838] border border-emerald-500/35 text-xs font-bold text-emerald-300 transition"
            >
              <ShieldCheck className="w-3.5 h-3.5" />
              <span>Sign In to Sync</span>
            </button>
          )}

          <button
            onClick={() => downloadSessionsCSV(filteredSessions)}
            disabled={filteredSessions.length === 0}
            className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-[#181C26] hover:bg-[#222838] border border-[#2B3245] text-xs font-semibold text-gray-300 hover:text-white transition disabled:opacity-40"
          >
            <Download className="w-3.5 h-3.5 text-sky-400" />
            <span className="hidden sm:inline">Sessions CSV</span>
          </button>

          <button
            onClick={() => downloadHandsCSV(filteredHands)}
            disabled={filteredHands.length === 0}
            className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-[#181C26] hover:bg-[#222838] border border-[#2B3245] text-xs font-semibold text-gray-300 hover:text-white transition disabled:opacity-40"
          >
            <Download className="w-3.5 h-3.5 text-amber-400" />
            <span className="hidden sm:inline">Hands CSV</span>
          </button>

          {onOpenVoiceHand && (
            <button
              onClick={onOpenVoiceHand}
              className="flex items-center space-x-1.5 px-3 py-2 rounded-lg bg-primary/15 hover:bg-primary/25 border border-primary/40 text-xs font-bold text-primary transition"
            >
              <Mic className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">Talk Hand</span>
            </button>
          )}

          <button
            onClick={onOpenLibrary}
            className="flex items-center space-x-1.5 px-3.5 py-2 rounded-lg bg-primary hover:bg-orange-600 text-xs font-bold text-white shadow-lg shadow-orange-950/40 transition"
          >
            <Library className="w-3.5 h-3.5" />
            <span>Library ({hands.length})</span>
          </button>
        </div>
      </header>

      <div className="p-6 space-y-6 max-w-[1440px] w-full mx-auto">
        {syncError && (
          <div className="flex items-center justify-between gap-3 px-4 py-3 rounded-xl bg-rose-500/10 border border-rose-500/30 text-xs text-rose-300">
            <div className="flex items-center space-x-2">
              <AlertCircle className="w-4 h-4 shrink-0 text-rose-400" />
              <span>{syncError}</span>
            </div>
            <button onClick={onSyncNow} className="px-2.5 py-1 rounded bg-rose-500/20 hover:bg-rose-500/30 font-bold text-rose-200">
              Retry
            </button>
          </div>
        )}

        {/* Bankroll & Performance KPI Strip */}
        <section className="grid grid-cols-2 md:grid-cols-3 xl:grid-cols-6 gap-3.5">
          {/* Net Profit */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>Net Profit</span>
              <DollarSign className={`w-4 h-4 ${metrics.totalNetUSD >= 0 ? 'text-emerald-400' : 'text-rose-400'}`} />
            </div>
            <div className={`text-2xl font-extrabold font-mono mt-2 ${metrics.totalNetUSD >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
              {formatMoney(metrics.totalNetUSD, true)}
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              In {formatMoney(metrics.totalBuyIn)} • Out {formatMoney(metrics.totalCashOut)}
            </div>
          </div>

          {/* Hourly Rate */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>Hourly Rate</span>
              {metrics.hourlyRate >= 0 ? (
                <TrendingUp className="w-4 h-4 text-emerald-400" />
              ) : (
                <TrendingDown className="w-4 h-4 text-rose-400" />
              )}
            </div>
            <div className={`text-2xl font-extrabold font-mono mt-2 ${metrics.hourlyRate >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
              {formatMoney(metrics.hourlyRate, true)}
              <span className="text-xs font-semibold text-gray-400">/hr</span>
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              {metrics.totalHours.toFixed(1)} hrs logged
            </div>
          </div>

          {/* Sessions & Volume */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>Sessions</span>
              <Clock className="w-4 h-4 text-sky-400" />
            </div>
            <div className="text-2xl font-extrabold font-mono text-white mt-2">
              {filteredSessions.length}
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              {metrics.winningSessions} winning • ~{metrics.estTotalHandsDealt.toLocaleString()} dealt
            </div>
          </div>

          {/* True VPIP / PFR */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>VPIP / PFR</span>
              <Layers className="w-4 h-4 text-primary" />
            </div>
            <div className="text-2xl font-extrabold font-mono text-white mt-2">
              {metrics.vpipPct.toFixed(0)}%
              <span className="text-gray-500 mx-1">/</span>
              <span className="text-primary">{metrics.pfrPct.toFixed(0)}%</span>
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              {metrics.vpipHands} VPIP • {metrics.pfrHands} PFR
            </div>
          </div>

          {/* Win Rate (Whiffed = Loss) */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>VPIP Win %</span>
              <CheckCircle2 className="w-4 h-4 text-emerald-400" />
            </div>
            <div className="text-2xl font-extrabold font-mono text-white mt-2">
              {metrics.winPct.toFixed(0)}%
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              {metrics.wonCount}W / {metrics.whiffedCount + metrics.lostPostflopCount}L (whiff = loss)
            </div>
          </div>

          {/* Whiffed vs Postflop Lost */}
          <div className="bg-[#13161F] border border-[#202534] rounded-xl p-4 flex flex-col justify-between">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-gray-400">
              <span>Whiffed Rate</span>
              <Sparkles className="w-4 h-4 text-amber-400" />
            </div>
            <div className="text-2xl font-extrabold font-mono text-amber-400 mt-2">
              {metrics.whiffPct.toFixed(0)}%
            </div>
            <div className="text-[11px] text-gray-500 mt-1">
              {metrics.whiffedCount} whiffed ($0 post) • {metrics.lostPostflopCount} lost
            </div>
          </div>
        </section>

        {/* Profit Curve + Quick Jump Recent Hands */}
        <section className="grid grid-cols-1 xl:grid-cols-3 gap-5">
          {/* Cumulative Bankroll Graph */}
          <div className="xl:col-span-2 bg-[#13161F] border border-[#202534] rounded-2xl p-5 flex flex-col justify-between">
            <div className="flex items-center justify-between mb-3">
              <div>
                <h2 className="text-sm font-bold text-white">Cumulative Live Bankroll Curve</h2>
                <p className="text-[11px] text-gray-400">
                  Chronological net results across your Table Mate sessions
                </p>
              </div>
              <span
                className={`text-xs font-mono font-bold px-2.5 py-1 rounded-lg border ${
                  metrics.totalNetUSD >= 0
                    ? 'bg-emerald-500/10 text-emerald-400 border-emerald-500/30'
                    : 'bg-rose-500/10 text-rose-400 border-rose-500/30'
                }`}
              >
                {formatMoney(metrics.totalNetUSD, true)} Total
              </span>
            </div>

            {chartSvg ? (
              <div className="w-full overflow-hidden">
                <svg
                  viewBox={`0 0 ${chartSvg.width} ${chartSvg.height}`}
                  className="w-full h-40 overflow-visible"
                  preserveAspectRatio="none"
                >
                  <defs>
                    <linearGradient id="tmBankrollFill" x1="0" y1="0" x2="0" y2="1">
                      <stop
                        offset="0%"
                        stopColor={chartSvg.isPositive ? '#10b981' : '#f43f5e'}
                        stopOpacity="0.32"
                      />
                      <stop
                        offset="100%"
                        stopColor={chartSvg.isPositive ? '#10b981' : '#f43f5e'}
                        stopOpacity="0.0"
                      />
                    </linearGradient>
                  </defs>

                  {/* Zero baseline */}
                  <line
                    x1="0"
                    y1={chartSvg.zeroY}
                    x2={chartSvg.width}
                    y2={chartSvg.zeroY}
                    stroke="#2B3245"
                    strokeDasharray="4 4"
                    strokeWidth="1"
                  />

                  <path d={chartSvg.areaPath} fill="url(#tmBankrollFill)" />
                  <path
                    d={chartSvg.linePath}
                    fill="none"
                    stroke={chartSvg.isPositive ? '#10b981' : '#f43f5e'}
                    strokeWidth="2.5"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />

                  {chartSvg.coords.map((c, idx) => (
                    <circle
                      key={idx}
                      cx={c.x}
                      cy={c.y}
                      r={idx === chartSvg.coords.length - 1 ? 4.5 : 2.5}
                      fill={c.value >= 0 ? '#10b981' : '#f43f5e'}
                      stroke="#0D0E11"
                      strokeWidth="1.5"
                    >
                      <title>{`${c.label}${c.venue ? ` (${c.venue})` : ''}: ${formatMoney(c.value, true)}`}</title>
                    </circle>
                  ))}
                </svg>
              </div>
            ) : (
              <div className="h-36 flex items-center justify-center text-xs text-gray-500 border border-dashed border-[#232838] rounded-xl">
                Sync at least 1 live session from Table Mate to view your bankroll curve.
              </div>
            )}
          </div>

          {/* Selected Session Hands OR Latest Synced Hands */}
          <div className="bg-[#13161F] border border-[#202534] rounded-2xl p-5 flex flex-col max-h-[340px]">
            <div className="flex items-start justify-between gap-2 mb-3 shrink-0">
              <div className="min-w-0">
                <div className="flex items-center space-x-2">
                  <h2 className="text-sm font-bold text-white truncate">
                    {selectedSession ? `${selectedSession.room} (${selectedSession.date})` : 'Latest Synced Hands'}
                  </h2>
                  {selectedSession && (
                    <span className="text-[10px] font-bold px-1.5 py-0.5 rounded bg-primary/15 text-primary border border-primary/30 shrink-0">
                      {displayedHands.length} {displayedHands.length === 1 ? 'hand' : 'hands'}
                    </span>
                  )}
                </div>
                <p className="text-[11px] text-gray-400">
                  {selectedSession
                    ? 'Amber border = VPIP hand missing full details'
                    : 'Click a session below to preview its hands here'}
                </p>
              </div>
              <div className="flex items-center space-x-2 shrink-0">
                {selectedSession ? (
                  <button
                    onClick={() => setSelectedSessionId(null)}
                    title="Back to Latest Synced Hands"
                    className="inline-flex items-center space-x-1 px-2 py-1 rounded-lg bg-[#1D2232] hover:bg-[#272E42] text-[10.5px] font-bold text-gray-300 hover:text-white transition"
                  >
                    <X className="w-3 h-3" />
                    <span>Latest</span>
                  </button>
                ) : (
                  <button
                    onClick={onOpenLibrary}
                    className="text-[11px] font-bold text-primary hover:underline flex items-center space-x-1"
                  >
                    <Library className="w-3 h-3" />
                    <span>All Hands</span>
                  </button>
                )}
              </div>
            </div>

            <div className="space-y-2 flex-1 overflow-y-auto pr-1">
              {displayedHands.length === 0 ? (
                <div className="h-full min-h-[140px] flex items-center justify-center text-xs text-gray-500 text-center px-4">
                  {selectedSession
                    ? 'No VPIP hands logged for this session.'
                    : 'No hands synced yet.'}
                </div>
              ) : (
                displayedHands.map(h => {
                  const isWhiffed = h.tags?.includes('Whiffed');
                  const missingDetails = isHandMissingDetails(h);
                  const c1 = h.heroCards[0];
                  const c2 = h.heroCards[1];
                  const suitSym = (s: string) =>
                    s === 's' ? '♠' : s === 'h' ? '♥' : s === 'd' ? '♦' : '♣';
                  return (
                    <div
                      key={h.id}
                      onClick={() => onSelectHand(h)}
                      className={`w-full flex items-center justify-between px-3 py-2 rounded-xl border transition text-left cursor-pointer group ${
                        missingDetails
                          ? 'bg-amber-500/[0.06] hover:bg-amber-500/[0.12] border-amber-500/70 shadow-[inset_3px_0_0_0_#f59e0b]'
                          : 'bg-[#181C27] hover:bg-[#202636] border-[#242A3B]'
                      }`}
                    >
                      <div className="flex items-center space-x-2 min-w-0">
                        <span className="px-1.5 py-0.5 rounded bg-[#0F1117] border border-[#2A3042] text-[11px] font-mono font-bold text-white shrink-0">
                          {c1.rank}
                          {suitSym(c1.suit)} {c2.rank}
                          {suitSym(c2.suit)}
                        </span>
                        <span className="text-[10px] font-bold uppercase px-1.5 py-0.5 rounded bg-primary/15 text-primary shrink-0">
                          {h.heroPosition}
                        </span>
                        <span className="text-xs text-gray-200 truncate">
                          {h.notes.split('\n')[0]?.replace(/^Table Mate Log:\s*/i, '') || h.room}
                        </span>
                      </div>
                      <div className="flex items-center space-x-1.5 shrink-0 ml-2">
                        {missingDetails && (
                          <button
                            type="button"
                            onClick={e => {
                              e.stopPropagation();
                              onFillHandDetails(h);
                            }}
                            title="Fill in full hand history (Paste or AI Voice)"
                            className="inline-flex items-center space-x-1 px-1.5 py-0.5 rounded bg-amber-500/20 hover:bg-amber-500 text-amber-300 hover:text-black border border-amber-500/50 text-[10px] font-bold transition"
                          >
                            <FilePlus2 className="w-3 h-3" />
                            <span>Details</span>
                          </button>
                        )}
                        <span
                          className={`text-[10px] font-bold uppercase px-1.5 py-0.5 rounded ${
                            h.won
                              ? 'bg-emerald-500/15 text-emerald-400'
                              : isWhiffed
                              ? 'bg-amber-500/15 text-amber-400'
                              : 'bg-rose-500/15 text-rose-400'
                          }`}
                        >
                          {h.won ? 'Won' : isWhiffed ? 'Whiffed' : 'Lost'}
                        </span>
                        <ChevronRight className="w-3.5 h-3.5 text-gray-500 group-hover:text-white transition" />
                      </div>
                    </div>
                  );
                })
              )}
            </div>

            {selectedSession && (
              <div className="pt-3 mt-2 border-t border-[#202534] flex items-center justify-between shrink-0">
                <span className="text-[10.5px] text-gray-400">
                  Open full table & filters in Hand Library
                </span>
                <button
                  type="button"
                  onClick={() => onOpenSessionInLibrary(selectedSession.id)}
                  className="inline-flex items-center space-x-1 px-2.5 py-1 rounded-lg bg-primary hover:bg-orange-600 text-[11px] font-bold text-white transition"
                >
                  <span>Study Session</span>
                  <ChevronRight className="w-3 h-3" />
                </button>
              </div>
            )}
          </div>
        </section>

        {/* Sessions Ledger Table */}
        <section className="bg-[#13161F] border border-[#202534] rounded-2xl overflow-hidden">
          <div className="px-5 py-4 border-b border-[#202534] flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center space-x-2">
              <Calendar className="w-4 h-4 text-primary" />
              <h2 className="text-sm font-bold text-white">Live Sessions Ledger</h2>
              <span className="text-[11px] text-gray-400">
                Click a row to preview its hands above • Click <strong className="text-primary">Study &gt;</strong> to open all hands in Library
              </span>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <div className="relative">
                <Search className="w-3.5 h-3.5 text-gray-500 absolute left-2.5 top-2.5" />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={e => setSearchQuery(e.target.value)}
                  placeholder="Filter venue, stakes, date..."
                  className="bg-[#0F1117] border border-[#282E40] rounded-lg pl-8 pr-3 py-1.5 text-xs text-white placeholder-gray-500 focus:outline-none focus:border-primary w-52"
                />
              </div>

              <select
                value={venueFilter}
                onChange={e => setVenueFilter(e.target.value)}
                className="bg-[#0F1117] border border-[#282E40] rounded-lg px-3 py-1.5 text-xs text-white focus:outline-none focus:border-primary"
              >
                <option value="ALL">All Venues ({uniqueVenues.length})</option>
                {uniqueVenues.map(v => (
                  <option key={v} value={v}>
                    {v}
                  </option>
                ))}
              </select>
            </div>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse">
              <thead>
                <tr className="bg-[#161924] text-[10.5px] font-bold uppercase tracking-wider text-gray-400 border-b border-[#202534]">
                  <th className="py-3 px-4">Date & Time</th>
                  <th className="py-3 px-4">Venue & Game</th>
                  <th className="py-3 px-3 text-right">Duration</th>
                  <th className="py-3 px-3 text-right">Buy-In</th>
                  <th className="py-3 px-3 text-right">Cash-Out</th>
                  <th className="py-3 px-3 text-right">Net Profit</th>
                  <th className="py-3 px-3 text-right">$/Hr</th>
                  <th className="py-3 px-3 text-center">Hands (W/Wh/L)</th>
                  <th className="py-3 px-4 text-right">Study</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#1C202E] text-xs">
                {filteredSessions.length === 0 ? (
                  <tr>
                    <td colSpan={9} className="py-10 text-center text-gray-500">
                      No Table Mate sessions match this filter.
                    </td>
                  </tr>
                ) : (
                  filteredSessions.map(s => {
                    const hrs = (s.durationMinutes || 0) / 60;
                    const hourly = hrs >= 0.08 ? s.netResultUSD / hrs : null;
                    const isLive = s.status === 'active' || s.status === 'live';
                    const isSelectedRow = selectedSessionId === s.id;
                    return (
                      <tr
                        key={s.id}
                        onClick={() => setSelectedSessionId(prev => (prev === s.id ? null : s.id))}
                        className={`transition cursor-pointer group ${
                          isSelectedRow
                            ? 'bg-primary/[0.12] shadow-[inset_3px_0_0_0_#f97316]'
                            : 'hover:bg-[#191D2A]'
                        }`}
                      >
                        <td className="py-3 px-4 whitespace-nowrap">
                          <div className="font-bold text-white flex items-center space-x-1.5">
                            <span>{s.date}</span>
                            {isLive && (
                              <span className="text-[9px] font-extrabold uppercase px-1.5 py-0.5 rounded bg-emerald-500/20 text-emerald-400 border border-emerald-500/40">
                                LIVE
                              </span>
                            )}
                          </div>
                          <div className="text-[11px] text-gray-500">
                            {formatTimeRange(s.createdAt, s.endedAt)}
                          </div>
                        </td>
                        <td className="py-3 px-4">
                          <div className="font-semibold text-gray-200">{s.room}</div>
                          <div className="text-[11px] text-gray-500">{s.stakes}</div>
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-gray-300 whitespace-nowrap">
                          {formatDuration(s.durationMinutes)}
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-gray-400 whitespace-nowrap">
                          {formatMoney(s.buyIn || 0)}
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-gray-300 whitespace-nowrap">
                          {formatMoney(s.cashOut || 0)}
                        </td>
                        <td
                          className={`py-3 px-3 text-right font-mono font-bold whitespace-nowrap ${
                            s.netResultUSD > 0
                              ? 'text-emerald-400'
                              : s.netResultUSD < 0
                              ? 'text-rose-400'
                              : 'text-gray-300'
                          }`}
                        >
                          {formatMoney(s.netResultUSD, true)}
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-gray-400 whitespace-nowrap">
                          {hourly !== null ? `${formatMoney(hourly, true)}/hr` : '—'}
                        </td>
                        <td className="py-3 px-3 text-center whitespace-nowrap">
                          <div className="inline-flex items-center space-x-1 text-[11px] font-mono">
                            <span className="font-bold text-white">{s.handCount}</span>
                            <span className="text-gray-600">(</span>
                            <span className="text-emerald-400">{s.wonHandsCount ?? 0}</span>
                            <span className="text-gray-600">/</span>
                            <span className="text-amber-400">{s.whiffedHandsCount ?? 0}</span>
                            <span className="text-gray-600">/</span>
                            <span className="text-rose-400">{s.lostHandsCount ?? 0}</span>
                            <span className="text-gray-600">)</span>
                          </div>
                        </td>
                        <td className="py-3 px-4 text-right whitespace-nowrap">
                          <button
                            type="button"
                            onClick={e => {
                              e.stopPropagation();
                              onOpenSessionInLibrary(s.id);
                            }}
                            title="Open all hands from this session in Hand Library"
                            className={`inline-flex items-center space-x-1 px-2.5 py-1 rounded-lg text-[11px] font-bold transition ${
                              isSelectedRow
                                ? 'bg-primary text-white shadow-md shadow-orange-950/50 hover:bg-orange-500'
                                : 'bg-[#1D2232] hover:bg-primary text-gray-300 hover:text-white'
                            }`}
                          >
                            <span>Study</span>
                            <ChevronRight className="w-3 h-3" />
                          </button>
                        </td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
        </section>

        {/* Bottom 3-Column Analytics Row: Positions, Mental Game / Mood, Venues */}
        <section className="grid grid-cols-1 lg:grid-cols-3 gap-5 pb-6">
          {/* Position Breakdown */}
          <div className="bg-[#13161F] border border-[#202534] rounded-2xl p-5">
            <div className="flex items-center space-x-2 mb-4">
              <Layers className="w-4 h-4 text-primary" />
              <h3 className="text-sm font-bold text-white">Position Breakdown</h3>
            </div>
            {positionStats.length === 0 ? (
              <p className="text-xs text-gray-500">No positional hand data yet.</p>
            ) : (
              <div className="space-y-2.5">
                {positionStats.map(p => {
                  const winRate = p.total > 0 ? Math.round((p.won / p.total) * 100) : 0;
                  const pfrRate = p.total > 0 ? Math.round((p.pfr / p.total) * 100) : 0;
                  return (
                    <div key={p.pos} className="space-y-1">
                      <div className="flex items-center justify-between text-xs">
                        <div className="flex items-center space-x-2">
                          <span className="w-12 font-mono font-bold text-white">{p.pos}</span>
                          <span className="text-[11px] text-gray-400">{p.total} hands</span>
                        </div>
                        <div className="flex items-center space-x-2 text-[11px] font-mono">
                          <span className="text-primary">PFR {pfrRate}%</span>
                          <span className="text-emerald-400">Win {winRate}%</span>
                          {p.whiffed > 0 && <span className="text-amber-400">{p.whiffed} wh</span>}
                        </div>
                      </div>
                      <div className="h-1.5 w-full bg-[#1C2130] rounded-full overflow-hidden flex">
                        <div
                          className="bg-emerald-500 h-full"
                          style={{ width: `${(p.won / p.total) * 100}%` }}
                        />
                        <div
                          className="bg-amber-400 h-full"
                          style={{ width: `${(p.whiffed / p.total) * 100}%` }}
                        />
                        <div
                          className="bg-rose-500 h-full"
                          style={{ width: `${(p.lost / p.total) * 100}%` }}
                        />
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          {/* Mental Game / Mood Check-Ins */}
          <div className="bg-[#13161F] border border-[#202534] rounded-2xl p-5">
            <div className="flex items-center justify-between mb-4">
              <div className="flex items-center space-x-2">
                <Brain className="w-4 h-4 text-sky-400" />
                <h3 className="text-sm font-bold text-white">Mental Game & Mood</h3>
              </div>
              <span className="text-[11px] text-gray-400">{moodStats.total} check-ins</span>
            </div>
            {moodStats.items.length === 0 ? (
              <p className="text-xs text-gray-500">No mood check-ins logged yet.</p>
            ) : (
              <div className="space-y-3">
                {moodStats.items.slice(0, 6).map(item => {
                  const isNegative = /tilt|tired|frustrat|bored|anxious|bad/i.test(item.mood);
                  const isPositive = /focus|good|calm|sharp|locked|great|confident/i.test(item.mood);
                  const barColor = isNegative
                    ? 'bg-rose-500'
                    : isPositive
                    ? 'bg-emerald-500'
                    : 'bg-sky-500';
                  return (
                    <div key={item.mood} className="space-y-1">
                      <div className="flex items-center justify-between text-xs">
                        <span className="font-semibold text-gray-200">{item.mood}</span>
                        <span className="font-mono text-[11px] text-gray-400">
                          {item.count} ({item.pct}%)
                        </span>
                      </div>
                      <div className="h-1.5 w-full bg-[#1C2130] rounded-full overflow-hidden">
                        <div className={`h-full rounded-full ${barColor}`} style={{ width: `${item.pct}%` }} />
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          {/* Venues / Cardrooms Summary */}
          <div className="bg-[#13161F] border border-[#202534] rounded-2xl p-5">
            <div className="flex items-center space-x-2 mb-4">
              <MapPin className="w-4 h-4 text-emerald-400" />
              <h3 className="text-sm font-bold text-white">Cardrooms & Venues</h3>
            </div>
            {venueStats.length === 0 ? (
              <p className="text-xs text-gray-500">No venues logged yet.</p>
            ) : (
              <div className="space-y-2.5">
                {venueStats.map(v => {
                  const hrs = v.minutes / 60;
                  const hrRate = hrs >= 0.1 ? v.net / hrs : null;
                  return (
                    <button
                      key={v.venue}
                      onClick={() => setVenueFilter(venueFilter === v.venue ? 'ALL' : v.venue)}
                      className={`w-full flex items-center justify-between px-3 py-2.5 rounded-xl border transition text-left ${
                        venueFilter === v.venue
                          ? 'bg-primary/15 border-primary/50'
                          : 'bg-[#171B26] hover:bg-[#1E2332] border-[#23293A]'
                      }`}
                    >
                      <div className="min-w-0">
                        <div className="text-xs font-bold text-white truncate">{v.venue}</div>
                        <div className="text-[11px] text-gray-400">
                          {v.sessions} sess • {formatDuration(v.minutes)} • {v.hands} hands
                        </div>
                      </div>
                      <div className="text-right shrink-0 ml-2">
                        <div
                          className={`text-xs font-mono font-bold ${
                            v.net >= 0 ? 'text-emerald-400' : 'text-rose-400'
                          }`}
                        >
                          {formatMoney(v.net, true)}
                        </div>
                        <div className="text-[10.5px] font-mono text-gray-500">
                          {hrRate !== null ? `${formatMoney(hrRate, true)}/hr` : '—'}
                        </div>
                      </div>
                    </button>
                  );
                })}
              </div>
            )}
          </div>
        </section>
      </div>
    </div>
  );
};
