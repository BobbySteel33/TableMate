import React, { useState, useEffect, useCallback } from 'react';
import {
  HandRecord,
  Session,
  PlayerProfile,
  SpotStatistic,
  Position,
  TableMateCheckIn
} from './types/poker';
import {
  initializeStorage,
  getAllHands,
  getAllSessions,
  getAllProfiles,
  getCustomPresets,
  getSettings,
  saveHand,
  saveMultipleHands,
  deleteHand,
  deleteHands,
  saveSession,
  saveMultipleSessions,
  clearCloudSyncedRecords,
  saveProfile,
  saveSettings,
  saveCustomPreset,
  AppSettings,
  DEFAULT_SETTINGS
} from './utils/storage';
import { RangePreset } from './utils/rangeMatrixUtils';
import { evaluateShowdownResult, normalizeWinnersList } from './utils/showdownEvaluator';
import { ensureStreetDealActions } from './utils/replayerTimeline';
import { SAMPLE_HANDS } from './data/sampleHands';
import { TableMateDashboardView } from './components/TableMateDashboardView';
import { HandLibraryView } from './components/HandLibraryView';
import { InteractiveReplayer } from './components/InteractiveReplayer';
import { PlayerProfilesView } from './components/PlayerProfilesView';
import { MySpotsView } from './components/MySpotsView';
import { LiveSessionPWAView } from './components/LiveSessionPWAView';
import { AuthModal } from './components/AuthModal';
import { VoiceHandModal } from './components/VoiceHandModal';
import { AI_VOICE_SESSION_ID, AI_VOICE_SESSION_NAME } from './utils/geminiHandParser';
import { HandImporterModal } from './components/HandImporterModal';
import { SettingsModal } from './components/SettingsModal';
import { FillHandDetailsModal } from './components/FillHandDetailsModal';
import {
  fetchAndConvertTableMateData,
  mergeSyncedTableMateData,
  syncEnrichedHandToSupabase,
  insertHandIntoSupabaseSession,
  upsertLiveSessionToSupabase,
  insertCheckInIntoSupabase
} from './utils/supabaseTableMateSync';
import {
  SupabaseAuthSession,
  getStoredAuthSession,
  getValidAuthSession,
  signOutFromSupabase
} from './utils/supabaseAuth';
import {
  LayoutDashboard,
  Library,
  PlaySquare,
  Mic,
  Sparkles,
  Users,
  Target,
  Settings as SettingsIcon,
  Flame,
  UploadCloud,
  RefreshCw,
  Radio,
  UserCircle
} from 'lucide-react';

function normalizeHandRecord(hand: HandRecord): { hand: HandRecord; changed: boolean } {
  let changed = false;
  const updated: HandRecord = { ...hand, players: [...hand.players], actions: [...hand.actions] };

  // 1. Fix position if 8-max and Hero was mistakenly labeled HJ instead of CO
  const btnPlayer = updated.players.find(p => p.position === 'BTN');
  const btnSeat = btnPlayer ? btnPlayer.seatNumber : 8;
  const sortedSeats = updated.players.map(p => p.seatNumber).sort((a, b) => a - b);
  const n = sortedSeats.length;

  if (n === 8) {
    const btnIdx = sortedSeats.indexOf(btnSeat) >= 0 ? sortedSeats.indexOf(btnSeat) : 0;
    const order: Position[] = ['BTN', 'SB', 'BB', 'UTG', 'UTG+1', 'LJ', 'HJ', 'CO'];
    for (let i = 0; i < n; i++) {
      const s = sortedSeats[(btnIdx + i) % n];
      const correctPos = order[i];
      const pIdx = updated.players.findIndex(p => p.seatNumber === s);
      if (pIdx >= 0 && updated.players[pIdx].position !== correctPos) {
        updated.players[pIdx] = { ...updated.players[pIdx], position: correctPos };
        changed = true;
      }
    }
    const heroPlayer = updated.players.find(p => p.seatNumber === updated.heroSeat);
    if (heroPlayer && updated.heroPosition !== heroPlayer.position) {
      updated.heroPosition = heroPlayer.position;
      changed = true;
    }
    // Update playerPosition on actions
    for (let i = 0; i < updated.actions.length; i++) {
      const act = updated.actions[i];
      const pl = updated.players.find(p => p.seatNumber === act.playerSeat);
      if (pl && act.playerPosition !== pl.position) {
        updated.actions[i] = { ...act, playerPosition: pl.position };
        changed = true;
      }
    }
  }

  // 2. Ensure dedicated Dealer deal steps exist before Flop, Turn, and River
  const runningPot = updated.actions[updated.actions.length - 1]?.potAfter || updated.totalPot;
  const bb = updated.bigBlind || 2;

  const dealNormalized = ensureStreetDealActions(updated);
  if (dealNormalized.changed) {
    updated.actions = dealNormalized.actions;
    changed = true;
  }

  // 3. Add showdown actions if showdown cards exist but no showdown action in actions
  if (updated.showdownCards && Object.keys(updated.showdownCards).length > 0 && !updated.actions.some(a => a.actionType === 'showdown')) {
    for (const [pName, cards] of Object.entries(updated.showdownCards)) {
      const pl = updated.players.find(p => p.name.toLowerCase() === pName.toLowerCase() || p.position === pName);
      updated.actions.push({
        id: `act_showdown_${pName}_${updated.id}`,
        street: 'river',
        playerSeat: pl?.seatNumber || updated.heroSeat,
        playerPosition: pl?.position || 'UTG',
        playerName: pName,
        actionType: 'showdown',
        amount: 0,
        amountBB: 0,
        potAfter: runningPot,
        potAfterBB: Math.round((runningPot / bb) * 10) / 10,
        isHero: pName.toLowerCase() === 'hero',
        description: `${pName} shows [${cards[0].rank}${cards[0].suit} ${cards[1].rank}${cards[1].suit}]`
      });
      changed = true;
    }
  }

  // 4. Repair legacy cached sample hands whose stacks/actions/potType had math errors (preserving user ranges/avatars/notes)
  if (updated.id === 'hand_vinton_aa' && (updated.potType === 'SRP' || updated.totalPot === 330 || updated.won)) {
    const cleanSample = SAMPLE_HANDS.find(h => h.id === 'hand_vinton_aa');
    if (cleanSample) {
      updated.potType = cleanSample.potType;
      updated.totalPot = cleanSample.totalPot;
      updated.totalPotBB = cleanSample.totalPotBB;
      updated.effectiveStack = cleanSample.effectiveStack;
      updated.effectiveStackBB = cleanSample.effectiveStackBB;
      updated.actions = cleanSample.actions.map(a => ({ ...a }));
      updated.players = cleanSample.players.map(sp => {
        const existing = updated.players.find(p => p.id === sp.id || p.seatNumber === sp.seatNumber);
        return existing
          ? { ...sp, avatarSeed: existing.avatarSeed, archetype: existing.archetype || sp.archetype }
          : { ...sp };
      });
      // Re-append showdown action so BTN cards reveal at the final step
      const btnPlayer = updated.players.find(p => p.position === 'BTN');
      if (btnPlayer && cleanSample.showdownCards.BTN) {
        const c = cleanSample.showdownCards.BTN;
        updated.actions.push({
          id: `act_showdown_BTN_${updated.id}`,
          street: 'river',
          playerSeat: btnPlayer.seatNumber,
          playerPosition: btnPlayer.position,
          playerName: btnPlayer.name,
          actionType: 'showdown',
          amount: 0,
          amountBB: 0,
          potAfter: cleanSample.totalPot,
          potAfterBB: cleanSample.totalPotBB,
          isHero: false,
          description: `BTN shows [${c[0].rank}${c[0].suit} ${c[1].rank}${c[1].suit}]`
        });
      }
      changed = true;
    }
  }

  // 5. Deduplicate duplicate winners (e.g. SHOW DOWN + SUMMARY lines) and enrich hand rank
  const normalizedWinners = normalizeWinnersList(updated);
  if (normalizedWinners.changed) {
    updated.winners = normalizedWinners.winners;
    changed = true;
  }

  // 6. Authoritatively verify showdown winner, hand rank, and Hero net result using 7-card evaluator
  const verifiedShowdown = evaluateShowdownResult(updated);
  if (verifiedShowdown) {
    const curWinnerKey = (updated.winners || [])
      .map(w => `${w.name}:${w.position}:${w.handRankDescription || ''}`)
      .join('|');
    const newWinnerKey = verifiedShowdown.winners
      .map(w => `${w.name}:${w.position}:${w.handRankDescription || ''}`)
      .join('|');
    const signMismatch =
      (verifiedShowdown.won && (updated.netResult || 0) < 0) ||
      (!verifiedShowdown.won && (updated.netResult || 0) > 0);

    if (curWinnerKey !== newWinnerKey || updated.won !== verifiedShowdown.won || signMismatch) {
      updated.winners = verifiedShowdown.winners;
      if (updated.won !== verifiedShowdown.won || signMismatch || updated.netResult === 0) {
        updated.won = verifiedShowdown.won;
        updated.netResult = verifiedShowdown.netResult;
        updated.netResultBB = verifiedShowdown.netResultBB;
      }
      updated.totalPot = verifiedShowdown.totalPot;
      updated.totalPotBB = verifiedShowdown.totalPotBB;
      changed = true;
    }
  }

  return { hand: updated, changed };
}

export default function App() {
  const [activeView, setActiveView] = useState<'live' | 'dashboard' | 'library' | 'replayer' | 'players' | 'spots'>(() => {
    try {
      const isStandalone =
        window.matchMedia?.('(display-mode: standalone)').matches ||
        (window.navigator as any).standalone === true;
      const hasActiveLive = Boolean(localStorage.getItem('tablemate_pwa_active_live_session_v1'));
      if (isStandalone || hasActiveLive) return 'live';
    } catch {}
    return 'dashboard';
  });
  const [hands, setHands] = useState<HandRecord[]>([]);
  const [sessions, setSessions] = useState<Session[]>([]);
  const [profiles, setProfiles] = useState<PlayerProfile[]>([]);
  const [customPresets, setCustomPresets] = useState<RangePreset[]>([]);
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [authSession, setAuthSession] = useState<SupabaseAuthSession | null>(() => getStoredAuthSession());
  
  const [selectedHandId, setSelectedHandId] = useState<string | null>(null);
  const [activeSessionId, setActiveSessionId] = useState<string | null>(null);
  const [isImporterOpen, setIsImporterOpen] = useState(false);
  const [isVoiceModalOpen, setIsVoiceModalOpen] = useState(false);
  const [isSettingsOpen, setIsSettingsOpen] = useState(false);
  const [isAuthModalOpen, setIsAuthModalOpen] = useState(false);
  const [handToEnrich, setHandToEnrich] = useState<HandRecord | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [isSyncingCloud, setIsSyncingCloud] = useState(false);
  const [lastSyncedAt, setLastSyncedAt] = useState<string | null>(null);
  const [syncError, setSyncError] = useState<string | null>(null);

  // Detect optional AI Edition URL launch (?mode=ai or ?ai=1)
  const launchedInAIMode = useCallback(() => {
    try {
      const params = new URLSearchParams(window.location.search);
      return params.get('mode') === 'ai' || params.get('ai') === '1';
    } catch {
      return false;
    }
  }, []);

  // Sync live Table Mate sessions, mood check-ins, and hands from Supabase (strictly authenticated per-user)
  const syncTableMateFromCloud = useCallback(
    async (
      overrideUrl?: string,
      overrideKey?: string,
      overrideAuth?: SupabaseAuthSession | null
    ): Promise<{ ok: boolean; msg: string }> => {
      setIsSyncingCloud(true);
      setSyncError(null);
      try {
        const currentSettings = await getSettings();
        const url = overrideUrl || currentSettings.supabaseUrl;
        const key = overrideKey || currentSettings.supabaseAnonKey;

        const validAuth =
          overrideAuth !== undefined ? overrideAuth : await getValidAuthSession(url, key);
        setAuthSession(validAuth);

        if (!validAuth?.accessToken) {
          return {
            ok: false,
            msg: 'Sign in to sync your private Table Mate cloud sessions.'
          };
        }

        const syncSummary = await fetchAndConvertTableMateData(url, key, validAuth.accessToken);
        const [existingH, existingS] = await Promise.all([getAllHands(), getAllSessions()]);
        const { mergedHands, mergedSessions } = mergeSyncedTableMateData(existingH, existingS, syncSummary);

        const normalizedMerged = mergedHands.map(h => normalizeHandRecord(h).hand);

        await Promise.all([
          saveMultipleHands(normalizedMerged),
          saveMultipleSessions(mergedSessions)
        ]);

        setHands(normalizedMerged);
        setSessions(mergedSessions);
        setLastSyncedAt(syncSummary.syncedAt);
        setSelectedHandId(prev => prev || normalizedMerged[0]?.id || null);

        return {
          ok: true,
          msg: `Synced ${syncSummary.sessionsCount} sessions & ${syncSummary.handsCount} hands`
        };
      } catch (err: any) {
        const msg = err?.message || 'Failed to sync Table Mate cloud data.';
        setSyncError(msg);
        console.error('Table Mate Supabase sync error:', err);
        return { ok: false, msg };
      } finally {
        setIsSyncingCloud(false);
      }
    },
    []
  );

  // Load data from IndexedDB, then auto-sync from Supabase ONLY if signed in
  const refreshData = useCallback(async () => {
    try {
      await initializeStorage();
      const [allH, allS, allP, allPresets, appSettings] = await Promise.all([
        getAllHands(),
        getAllSessions(),
        getAllProfiles(),
        getCustomPresets(),
        getSettings()
      ]);

      // Auto-normalize any hands that need position or street action repairs
      let handsModified = false;
      const normalizedHands = allH.map(h => {
        const { hand: normHand, changed } = normalizeHandRecord(h);
        if (changed) handsModified = true;
        return normHand;
      });

      if (handsModified) {
        saveMultipleHands(normalizedHands).catch(e => console.error('Failed to auto-save normalized hands', e));
      }

      setHands(normalizedHands);
      setSessions(allS);
      setProfiles(allP);
      setCustomPresets(allPresets);
      if (launchedInAIMode() && !appSettings.aiVoiceModeEnabled) {
        const aiEnabledSettings: AppSettings = { ...appSettings, aiVoiceModeEnabled: true };
        setSettings(aiEnabledSettings);
        saveSettings(aiEnabledSettings).catch(() => {});
      } else {
        setSettings(appSettings);
      }

      // Default selected hand to first hand
      if (normalizedHands.length > 0) {
        setSelectedHandId(prev => prev || normalizedHands[0].id);
      }

      // Check existing auth session; only auto-sync cloud if user is explicitly signed in
      const validAuth = await getValidAuthSession(appSettings.supabaseUrl, appSettings.supabaseAnonKey);
      setAuthSession(validAuth);

      if (validAuth?.accessToken && appSettings.autoSyncTableMate !== false) {
        syncTableMateFromCloud(appSettings.supabaseUrl, appSettings.supabaseAnonKey, validAuth).catch(() => {});
      }
    } catch (err) {
      console.error('Error initializing data:', err);
    } finally {
      setIsLoading(false);
    }
  }, [launchedInAIMode, syncTableMateFromCloud]);

  useEffect(() => {
    refreshData();
  }, [refreshData]);

  // Sign-In / Sign-Up success: store session and immediately pull this user's private cloud data
  const handleAuthSuccess = async (newAuth: SupabaseAuthSession) => {
    setAuthSession(newAuth);
    setSyncError(null);
    await syncTableMateFromCloud(settings.supabaseUrl, settings.supabaseAnonKey, newAuth);
  };

  // Sign-Out: clear auth token + wipe cached cloud-synced Table Mate rows from IndexedDB so accounts stay isolated
  const handleSignOut = async () => {
    await signOutFromSupabase(settings.supabaseUrl, settings.supabaseAnonKey);
    setAuthSession(null);
    setLastSyncedAt(null);
    setSyncError(null);
    await clearCloudSyncedRecords();
    const [remainingH, remainingS] = await Promise.all([getAllHands(), getAllSessions()]);
    setHands(remainingH);
    setSessions(remainingS);
    setActiveSessionId(null);
    setSelectedHandId(remainingH[0]?.id || null);
  };

  // Live PWA Session handlers (always save locally to IndexedDB + sync privately to Supabase if signed in)
  const handleUpsertLiveSession = async (session: Session) => {
    await saveSession(session);
    setSessions(prev => {
      const exists = prev.some(s => s.id === session.id);
      return exists ? prev.map(s => (s.id === session.id ? session : s)) : [session, ...prev];
    });

    const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);
    if (validAuth?.accessToken) {
      upsertLiveSessionToSupabase(
        session,
        settings.supabaseUrl,
        settings.supabaseAnonKey,
        validAuth.accessToken,
        validAuth.user.id
      ).catch(() => {});
    }
  };

  const handleLogLiveHand = async (hand: HandRecord, updatedSession: Session, rawText: string) => {
    let savedHand = normalizeHandRecord(hand).hand;
    const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);

    if (validAuth?.accessToken && updatedSession.id.startsWith('tm_session_')) {
      // Ensure parent session exists in cloud first, then insert hand
      await upsertLiveSessionToSupabase(
        updatedSession,
        settings.supabaseUrl,
        settings.supabaseAnonKey,
        validAuth.accessToken,
        validAuth.user.id
      ).catch(() => {});

      const createdUuid = await insertHandIntoSupabaseSession(
        savedHand,
        updatedSession.id,
        rawText,
        settings.supabaseUrl,
        settings.supabaseAnonKey,
        validAuth.accessToken,
        validAuth.user.id
      ).catch(() => null);

      if (createdUuid) {
        savedHand = { ...savedHand, id: `tm_${createdUuid}` };
      }
    }

    await Promise.all([saveHand(savedHand), saveSession(updatedSession)]);
    setHands(prev => [savedHand, ...prev]);
    setSessions(prev => {
      const exists = prev.some(s => s.id === updatedSession.id);
      return exists
        ? prev.map(s => (s.id === updatedSession.id ? updatedSession : s))
        : [updatedSession, ...prev];
    });
  };

  const handleLogCheckIn = async (
    sessionId: string,
    checkIn: TableMateCheckIn,
    updatedSession: Session
  ) => {
    await saveSession(updatedSession);
    setSessions(prev => prev.map(s => (s.id === updatedSession.id ? updatedSession : s)));

    const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);
    if (validAuth?.accessToken) {
      insertCheckInIntoSupabase(
        sessionId,
        checkIn,
        settings.supabaseUrl,
        settings.supabaseAnonKey,
        validAuth.accessToken,
        validAuth.user.id
      ).catch(() => {});
    }
  };

  // Selected Hand Object
  const selectedHand = hands.find(h => h.id === selectedHandId) || hands[0] || null;

  // Hand selection from Library
  const handleSelectHand = (hand: HandRecord) => {
    setSelectedHandId(hand.id);
    setActiveView('replayer');
  };

  // Hand update (notes, tags, street ranges)
  const handleUpdateHand = async (updatedHand: HandRecord) => {
    await saveHand(updatedHand);
    setHands(prev => prev.map(h => (h.id === updatedHand.id ? updatedHand : h)));
  };

  // Enrich an existing quick-logged VPIP hand with full hand history details (Manual, Paste, or AI Voice)
  const handleSaveEnrichedHand = async (
    enrichedHand: HandRecord,
    rawSourceText: string,
    launchReplayer: boolean
  ) => {
    const normalized = normalizeHandRecord({
      ...enrichedHand,
      needsDetails: enrichedHand.needsDetails ?? false,
    }).hand;
    await saveHand(normalized);
    setHands(prev => prev.map(h => (h.id === normalized.id ? normalized : h)));

    // Best-effort cloud sync back to Supabase for Table Mate hands (only when signed in)
    if (normalized.id.startsWith('tm_')) {
      const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);
      if (validAuth?.accessToken) {
        syncEnrichedHandToSupabase(
          normalized,
          rawSourceText,
          settings.supabaseUrl,
          settings.supabaseAnonKey,
          validAuth.accessToken
        ).catch(() => {});
      }
    }

    if (launchReplayer) {
      setSelectedHandId(normalized.id);
      setActiveView('replayer');
    }
  };

  // Save a newly dictated AI voice hand and launch it directly in the Interactive Replayer
  const handleSaveVoiceHand = async (newHand: HandRecord) => {
    await saveHand(newHand);
    const updatedHands = [newHand, ...hands];
    setHands(updatedHands);

    const targetSessionId = AI_VOICE_SESSION_ID;
    const targetSessionName = AI_VOICE_SESSION_NAME;
    const targetRoom = 'AI Voice Lab';

    const sessionHands = updatedHands.filter(h => h.sessionId === targetSessionId);
    const existingSession = sessions.find(s => s.id === targetSessionId);
    const updatedSession: Session = {
      id: targetSessionId,
      name: targetSessionName,
      date: new Date().toISOString().split('T')[0],
      room: targetRoom,
      stakes: newHand.stakes,
      handCount: sessionHands.length,
      netResultBB: Math.round(sessionHands.reduce((acc, h) => acc + (h.netResultBB || 0), 0) * 10) / 10,
      netResultUSD: Math.round(sessionHands.reduce((acc, h) => acc + (h.netResult || 0), 0) * 100) / 100
    };
    await saveSession(updatedSession);
    if (existingSession) {
      setSessions(prev => prev.map(s => (s.id === targetSessionId ? updatedSession : s)));
    } else {
      setSessions(prev => [updatedSession, ...prev]);
    }

    setSelectedHandId(newHand.id);
    setActiveView('replayer');
  };

  // Import complete handler (supports adding directly into an existing session OR creating a new session)
  const handleImportComplete = async (
    importedHands: HandRecord[],
    targetSession: Session,
    isExistingSession = false,
    rawText = ''
  ) => {
    const normalizedImported = importedHands.map(h => normalizeHandRecord(h).hand);
    const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);

    // If adding into a Table Mate cloud session while signed in, best-effort INSERT into Supabase
    const finalHands: HandRecord[] = [];
    for (const h of normalizedImported) {
      if (isExistingSession && targetSession.id.startsWith('tm_session_') && validAuth?.accessToken) {
        const createdUuid = await insertHandIntoSupabaseSession(
          h,
          targetSession.id,
          rawText,
          settings.supabaseUrl,
          settings.supabaseAnonKey,
          validAuth.accessToken,
          validAuth.user.id
        );
        if (createdUuid) {
          finalHands.push({ ...h, id: `tm_${createdUuid}`, needsDetails: false });
          continue;
        }
      }
      finalHands.push({ ...h, needsDetails: false });
    }

    await saveMultipleHands(finalHands);
    await saveSession(targetSession);
    setHands(prev => [...finalHands, ...prev]);
    if (isExistingSession) {
      setSessions(prev => prev.map(s => (s.id === targetSession.id ? targetSession : s)));
    } else {
      setSessions(prev => [targetSession, ...prev]);
    }
    setActiveSessionId(targetSession.id);
    if (finalHands.length > 0) {
      setSelectedHandId(finalHands[0].id);
    }
    setActiveView('library');
  };

  // Move existing hands into another session (e.g. from Pasted Session into last night's Table Mate session)
  const handleMoveHandsToSession = async (handIds: string[], targetSessionId: string) => {
    const targetSession = sessions.find(s => s.id === targetSessionId);
    if (!targetSession || handIds.length === 0) return;

    const validAuth = await getValidAuthSession(settings.supabaseUrl, settings.supabaseAnonKey);
    const idSet = new Set(handIds);
    const isTmTarget =
      targetSession.id.startsWith('tm_session_') || targetSession.source === 'tablemate';

    const updatedHandsToSave: HandRecord[] = [];
    const oldIdsToRemove: string[] = [];
    const replacementByOldId = new Map<string, HandRecord>();

    for (const h of hands) {
      if (!idSet.has(h.id)) continue;
      let moved: HandRecord = {
        ...h,
        sessionId: targetSession.id,
        sessionName: targetSession.name,
        room: targetSession.room || h.room,
        date: targetSession.date || h.date,
        tags: isTmTarget
          ? Array.from(new Set(['Table Mate', ...(h.tags || [])]))
          : h.tags
      };

      // If moving a locally imported hand into a Table Mate cloud session while signed in, INSERT into Supabase
      if (targetSession.id.startsWith('tm_session_') && !h.id.startsWith('tm_') && validAuth?.accessToken) {
        const createdUuid = await insertHandIntoSupabaseSession(
          moved,
          targetSession.id,
          moved.notes || '',
          settings.supabaseUrl,
          settings.supabaseAnonKey,
          validAuth.accessToken,
          validAuth.user.id
        );
        if (createdUuid) {
          oldIdsToRemove.push(h.id);
          moved = { ...moved, id: `tm_${createdUuid}`, needsDetails: false };
        }
      }

      updatedHandsToSave.push(moved);
      replacementByOldId.set(h.id, moved);
    }

    if (oldIdsToRemove.length > 0) {
      await deleteHands(oldIdsToRemove).catch(() => {});
    }
    await saveMultipleHands(updatedHandsToSave);

    const nextHands = hands.map(h => replacementByOldId.get(h.id) || h);
    setHands(nextHands);

    // Refresh live hand counts on sessions
    const nextSessions = sessions.map(s => ({
      ...s,
      handCount: nextHands.filter(h => h.sessionId === s.id).length
    }));
    await saveMultipleSessions(nextSessions);
    setSessions(nextSessions);

    setActiveSessionId(targetSession.id);
  };

  // Spot selection from My Spots view
  const handleSelectSpot = (spot: SpotStatistic) => {
    // If matching hands exist, filter library or open hand
    if (spot.matchingHandIds.length > 0) {
      const match = hands.find(h => spot.matchingHandIds.includes(h.id));
      if (match) {
        setSelectedHandId(match.id);
        setActiveView('replayer');
        return;
      }
    }
    setActiveView('library');
  };

  // Save custom preset
  const handleSaveCustomPreset = async (preset: RangePreset) => {
    await saveCustomPreset(preset);
    setCustomPresets(prev => [...prev, preset]);
  };

  // Update Profile Avatar
  const handleUpdateProfileAvatar = async (profileId: string, avatarId: string, archetype: any) => {
    const updatedProfiles = profiles.map(p => {
      if (p.id === profileId) {
        return { ...p, avatarSeed: avatarId, archetype };
      }
      return p;
    });
    setProfiles(updatedProfiles);
    const target = updatedProfiles.find(p => p.id === profileId);
    if (target) {
      await saveProfile(target);
    }
  };

  // Delete hands
  const handleDeleteHands = async (ids: string[]) => {
    const idSet = new Set(ids);
    setHands(prev => prev.filter(h => !idSet.has(h.id)));
    if (selectedHand && idSet.has(selectedHand.id)) {
      setSelectedHandId(null);
      setActiveView('library');
    }
    try {
      await deleteHands(ids);
    } catch (err) {
      console.error('Failed to delete hands from IndexedDB', err);
    }
  };

  const handleDeleteHand = async (id: string) => {
    await handleDeleteHands([id]);
  };

  // Update Settings
  const handleUpdateSettings = async (newSettings: AppSettings) => {
    setSettings(newSettings);
    await saveSettings(newSettings);
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center h-screen bg-[#0D0E11] text-gray-400">
        <div className="flex flex-col items-center space-y-3">
          <div className="w-8 h-8 border-2 border-primary border-t-transparent rounded-full animate-spin" />
          <span className="text-xs font-semibold uppercase tracking-wider">Loading Session Data...</span>
        </div>
      </div>
    );
  }

  return (
    <div className="flex flex-col md:flex-row h-[100dvh] w-screen bg-[#0D0E11] text-gray-200 overflow-hidden font-sans">
      
      {/* Desktop Far-Left Navigation Sidebar */}
      <aside className="hidden md:flex w-14 shrink-0 bg-[#0A0B0E] border-r border-[#1B1E26] flex-col items-center justify-between py-4 z-40 select-none">
        
        {/* Top: Logo & Main Navigation */}
        <div className="flex flex-col items-center space-y-6">
          
          {/* App Logo */}
          <button
            onClick={() => setActiveView('dashboard')}
            title="Table Mate Hand Analyzer / Database"
            className="w-9 h-9 rounded-xl bg-gradient-to-br from-primary to-orange-700 flex items-center justify-center text-white shadow-lg shadow-orange-950/50 hover:scale-105 transition"
          >
            <Flame className="w-5 h-5 fill-white" />
          </button>

          {/* Navigation Nav Icons */}
          <nav className="flex flex-col space-y-2">

            {/* Live Session / Stealth Chat (PWA Logger) */}
            <button
              onClick={() => setActiveView('live')}
              title="Live Session — Stealth Chat & VPIP Logger"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'live'
                  ? 'bg-emerald-500/15 text-emerald-400'
                  : 'text-emerald-400/80 hover:text-emerald-300 hover:bg-[#151720]'
              }`}
            >
              <Radio className="w-5 h-5" />
              {activeView === 'live' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-emerald-400 rounded-r" />
              )}
            </button>

            {/* Table Mate Hand Analyzer / Database Dashboard */}
            <button
              onClick={() => setActiveView('dashboard')}
              title="Table Mate Hand Analyzer / Database — Live Sessions & Bankroll"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'dashboard'
                  ? 'bg-[#1E2330] text-primary'
                  : 'text-gray-400 hover:text-white hover:bg-[#151720]'
              }`}
            >
              <LayoutDashboard className="w-5 h-5" />
              {activeView === 'dashboard' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-primary rounded-r" />
              )}
            </button>
            
            {/* Hand Library */}
            <button
              onClick={() => setActiveView('library')}
              title="Hand Library"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'library'
                  ? 'bg-[#1E2330] text-primary'
                  : 'text-gray-400 hover:text-white hover:bg-[#151720]'
              }`}
            >
              <Library className="w-5 h-5" />
              {activeView === 'library' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-primary rounded-r" />
              )}
            </button>

            {/* Replayer */}
            <button
              onClick={() => setActiveView('replayer')}
              title="Interactive Hand Replayer"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'replayer'
                  ? 'bg-[#1E2330] text-primary'
                  : 'text-gray-400 hover:text-white hover:bg-[#151720]'
              }`}
            >
              <PlaySquare className="w-5 h-5" />
              {activeView === 'replayer' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-primary rounded-r" />
              )}
            </button>

            {/* Optional AI Voice Hand Setup (visible when AI Voice Mode is enabled) */}
            {settings.aiVoiceModeEnabled && (
              <button
                onClick={() => setIsVoiceModalOpen(true)}
                title="Talk the Hand — AI Voice Setup (Gemini)"
                className={`p-2.5 rounded-xl transition relative group ${
                  isVoiceModalOpen
                    ? 'bg-primary text-white shadow-lg shadow-orange-950/50'
                    : 'bg-primary/15 text-primary hover:bg-primary hover:text-white border border-primary/30'
                }`}
              >
                <Mic className="w-5 h-5" />
              </button>
            )}

            {/* Player Profiles */}
            <button
              onClick={() => setActiveView('players')}
              title="Player Profiles & Archetypes"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'players'
                  ? 'bg-[#1E2330] text-primary'
                  : 'text-gray-400 hover:text-white hover:bg-[#151720]'
              }`}
            >
              <Users className="w-5 h-5" />
              {activeView === 'players' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-primary rounded-r" />
              )}
            </button>

            {/* My Spots */}
            <button
              onClick={() => setActiveView('spots')}
              title="My Spots Breakdown"
              className={`p-2.5 rounded-xl transition relative group ${
                activeView === 'spots'
                  ? 'bg-[#1E2330] text-primary'
                  : 'text-gray-400 hover:text-white hover:bg-[#151720]'
              }`}
            >
              <Target className="w-5 h-5" />
              {activeView === 'spots' && (
                <span className="absolute left-0 top-2 bottom-2 w-0.5 bg-primary rounded-r" />
              )}
            </button>

          </nav>
        </div>

        {/* Bottom: Account, AI Mode Toggle, Cloud Sync, Import & Settings */}
        <div className="flex flex-col items-center space-y-2.5">

          {/* Account / Private Cloud Login */}
          <button
            onClick={() => setIsAuthModalOpen(true)}
            title={
              authSession
                ? `Signed in as ${authSession.user.email} (Private Cloud Sync Active)`
                : 'Sign In / Create Private Account for Cloud Sync'
            }
            className={`w-9 h-9 rounded-xl flex items-center justify-center transition border ${
              authSession
                ? 'bg-emerald-600/20 border-emerald-500/45 text-emerald-300 font-extrabold text-xs uppercase'
                : 'bg-[#151822] border-[#252A37] text-gray-400 hover:text-white hover:border-emerald-500/40'
            }`}
          >
            {authSession ? (authSession.user.email || 'U')[0] : <UserCircle className="w-5 h-5" />}
          </button>

          {/* Quick Toggle for Optional AI Voice Edition */}
          <button
            onClick={() => {
              const nextEnabled = !settings.aiVoiceModeEnabled;
              handleUpdateSettings({ ...settings, aiVoiceModeEnabled: nextEnabled });
              if (nextEnabled) {
                setIsVoiceModalOpen(true);
              }
            }}
            title={
              settings.aiVoiceModeEnabled
                ? 'AI Voice Edition Active (Click to switch back to Standard Mode)'
                : 'Enable Optional AI Voice Edition (Talk hands in with Gemini API)'
            }
            className={`p-2.5 rounded-xl transition ${
              settings.aiVoiceModeEnabled
                ? 'bg-amber-500/15 text-amber-400 border border-amber-500/40 hover:bg-amber-500/25'
                : 'text-gray-500 hover:text-amber-400 hover:bg-[#151720]'
            }`}
          >
            <Sparkles className="w-5 h-5" />
          </button>

          {/* Quick Table Mate Private Cloud Sync */}
          <button
            onClick={() => {
              if (!authSession) {
                setIsAuthModalOpen(true);
              } else {
                syncTableMateFromCloud();
              }
            }}
            disabled={isSyncingCloud}
            title={authSession ? 'Sync Private Cloud Sessions & Hands' : 'Sign In to Sync Cloud Data'}
            className={`p-2.5 rounded-xl transition ${
              isSyncingCloud
                ? 'bg-emerald-500/15 text-emerald-400'
                : authSession
                ? 'text-emerald-400 hover:text-emerald-300 hover:bg-[#151720]'
                : 'text-gray-500 hover:text-emerald-400 hover:bg-[#151720]'
            }`}
          >
            <RefreshCw className={`w-5 h-5 ${isSyncingCloud ? 'animate-spin' : ''}`} />
          </button>

          {/* Quick Import Modal Trigger */}
          <button
            onClick={() => setIsImporterOpen(true)}
            title="Import Hands / ZIP Session"
            className="p-2.5 rounded-xl text-gray-400 hover:text-primary hover:bg-[#151720] transition"
          >
            <UploadCloud className="w-5 h-5" />
          </button>

          {/* Settings Modal Trigger */}
          <button
            onClick={() => setIsSettingsOpen(true)}
            title="App Settings"
            className="p-2.5 rounded-xl text-gray-400 hover:text-white hover:bg-[#151720] transition"
          >
            <SettingsIcon className="w-5 h-5" />
          </button>

        </div>

      </aside>

      {/* Main App Content View */}
      <main className="flex-1 flex flex-col min-h-0 overflow-hidden">
        {activeView === 'live' && (
          <LiveSessionPWAView
            defaultTableSize={settings.defaultLiveTableSize}
            authSession={authSession}
            onOpenAuthModal={() => setIsAuthModalOpen(true)}
            onUpsertLiveSession={handleUpsertLiveSession}
            onLogLiveHand={handleLogLiveHand}
            onLogCheckIn={handleLogCheckIn}
            onOpenSessionInLibrary={(sessionId) => {
              setActiveSessionId(sessionId);
              setActiveView('library');
            }}
            onOpenDashboard={() => setActiveView('dashboard')}
          />
        )}

        {activeView === 'dashboard' && (
          <TableMateDashboardView
            sessions={sessions}
            hands={hands}
            authSession={authSession}
            isSyncing={isSyncingCloud}
            lastSyncedAt={lastSyncedAt}
            syncError={syncError}
            onSyncNow={() => {
              if (!authSession) {
                setIsAuthModalOpen(true);
              } else {
                syncTableMateFromCloud();
              }
            }}
            onOpenAuthModal={() => setIsAuthModalOpen(true)}
            onStartLiveSession={() => setActiveView('live')}
            onOpenSessionInLibrary={(sessionId) => {
              setActiveSessionId(sessionId);
              setActiveView('library');
            }}
            onOpenLibrary={() => {
              setActiveSessionId(null);
              setActiveView('library');
            }}
            onSelectHand={handleSelectHand}
            onFillHandDetails={(h) => setHandToEnrich(h)}
            onOpenVoiceHand={settings.aiVoiceModeEnabled ? () => setIsVoiceModalOpen(true) : undefined}
          />
        )}

        {activeView === 'library' && (
          <HandLibraryView
            hands={hands}
            sessions={sessions}
            activeSessionId={activeSessionId}
            onSelectSession={setActiveSessionId}
            onSelectHand={handleSelectHand}
            onFillHandDetails={(h) => setHandToEnrich(h)}
            onMoveHandsToSession={handleMoveHandsToSession}
            onDeleteHand={handleDeleteHand}
            onDeleteHands={handleDeleteHands}
            fourColorDeck={settings.fourColorDeck}
            currencyMode={settings.currencyDisplay}
            onOpenImporter={() => setIsImporterOpen(true)}
            onOpenVoiceHand={settings.aiVoiceModeEnabled ? () => setIsVoiceModalOpen(true) : undefined}
          />
        )}

        {activeView === 'replayer' && selectedHand && (
          <InteractiveReplayer
            key={`${selectedHand.id}_${selectedHand.actions.length}_${selectedHand.needsDetails ? 'q' : 'f'}_${Math.round(selectedHand.effectiveStack)}_${Math.round(selectedHand.totalPot)}`}
            hand={selectedHand}
            onBackToLibrary={() => setActiveView('library')}
            onUpdateHand={handleUpdateHand}
            onDeleteHand={handleDeleteHand}
            onFillHandDetails={() => setHandToEnrich(selectedHand)}
            currencyMode={settings.currencyDisplay}
            fourColorDeck={settings.fourColorDeck}
            customPresets={customPresets}
            onSaveCustomPreset={handleSaveCustomPreset}
          />
        )}

        {activeView === 'players' && (
          <PlayerProfilesView
            profiles={profiles}
            onSelectProfile={(p) => {
              setActiveView('library');
            }}
            onLinkPreset={() => {}}
            onUpdateProfileAvatar={handleUpdateProfileAvatar}
          />
        )}

        {activeView === 'spots' && (
          <MySpotsView
            onSelectSpot={handleSelectSpot}
          />
        )}
      </main>

      {/* Mobile Bottom Navigation Bar (iPhone / Android PWA Home Screen) */}
      <nav
        className="md:hidden shrink-0 bg-[#0A0B0E]/95 backdrop-blur border-t border-[#1D212D] grid grid-cols-5 px-1 pt-1.5 z-40 select-none"
        style={{ paddingBottom: 'max(0.45rem, env(safe-area-inset-bottom))' }}
      >
        <button
          type="button"
          onClick={() => setActiveView('live')}
          className={`flex flex-col items-center justify-center py-1 rounded-lg transition ${
            activeView === 'live' ? 'text-emerald-400' : 'text-gray-400'
          }`}
        >
          <Radio className="w-5 h-5" />
          <span className="text-[10px] font-bold mt-0.5">Live</span>
        </button>

        <button
          type="button"
          onClick={() => setActiveView('dashboard')}
          className={`flex flex-col items-center justify-center py-1 rounded-lg transition ${
            activeView === 'dashboard' ? 'text-primary' : 'text-gray-400'
          }`}
        >
          <LayoutDashboard className="w-5 h-5" />
          <span className="text-[10px] font-bold mt-0.5">Home</span>
        </button>

        <button
          type="button"
          onClick={() => setActiveView('library')}
          className={`flex flex-col items-center justify-center py-1 rounded-lg transition ${
            activeView === 'library' ? 'text-primary' : 'text-gray-400'
          }`}
        >
          <Library className="w-5 h-5" />
          <span className="text-[10px] font-bold mt-0.5">Library</span>
        </button>

        <button
          type="button"
          onClick={() => setActiveView('replayer')}
          className={`flex flex-col items-center justify-center py-1 rounded-lg transition ${
            activeView === 'replayer' ? 'text-primary' : 'text-gray-400'
          }`}
        >
          <PlaySquare className="w-5 h-5" />
          <span className="text-[10px] font-bold mt-0.5">Replayer</span>
        </button>

        <button
          type="button"
          onClick={() => setIsAuthModalOpen(true)}
          className={`flex flex-col items-center justify-center py-1 rounded-lg transition ${
            authSession ? 'text-emerald-400' : 'text-gray-400'
          }`}
        >
          <UserCircle className="w-5 h-5" />
          <span className="text-[10px] font-bold mt-0.5">{authSession ? 'Cloud' : 'Sign In'}</span>
        </button>
      </nav>

      {/* Hand Importer Modal */}
      <HandImporterModal
        isOpen={isImporterOpen}
        onClose={() => setIsImporterOpen(false)}
        onImportComplete={handleImportComplete}
        sessions={sessions}
        defaultSessionId={activeSessionId}
        settings={settings}
      />

      {/* Optional AI Voice Hand Setup Modal */}
      <VoiceHandModal
        isOpen={isVoiceModalOpen}
        onClose={() => setIsVoiceModalOpen(false)}
        settings={settings}
        onUpdateSettings={handleUpdateSettings}
        onLaunchInReplayer={handleSaveVoiceHand}
      />

      {/* Fill In Hand Details Modal (Manual, Paste Single Hand, OR AI Voice) */}
      <FillHandDetailsModal
        hand={handToEnrich}
        isOpen={Boolean(handToEnrich)}
        onClose={() => setHandToEnrich(null)}
        settings={settings}
        onUpdateSettings={handleUpdateSettings}
        onSaveEnrichedHand={handleSaveEnrichedHand}
      />

      {/* Private Account Sign-In / Sign-Up Modal */}
      <AuthModal
        isOpen={isAuthModalOpen}
        onClose={() => setIsAuthModalOpen(false)}
        authSession={authSession}
        supabaseUrl={settings.supabaseUrl}
        supabaseAnonKey={settings.supabaseAnonKey}
        isSyncing={isSyncingCloud}
        lastSyncedAt={lastSyncedAt}
        onAuthSuccess={handleAuthSuccess}
        onSignOut={handleSignOut}
        onSyncNow={async () => {
          await syncTableMateFromCloud();
        }}
      />

      {/* Settings Modal */}
      <SettingsModal
        isOpen={isSettingsOpen}
        onClose={() => setIsSettingsOpen(false)}
        settings={settings}
        onUpdateSettings={handleUpdateSettings}
        onRefreshData={refreshData}
        onSyncTableMate={syncTableMateFromCloud}
      />

    </div>
  );
}
