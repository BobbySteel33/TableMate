import { HandAction } from '../types/poker';

const SOUND_PREF_KEY = 'tablemate_replayer_sound_v1';

let audioCtx: AudioContext | null = null;
let noiseBuffer: AudioBuffer | null = null;

export function getSoundEnabled(): boolean {
  try {
    const val = localStorage.getItem(SOUND_PREF_KEY);
    if (val === '0' || val === 'false') return false;
    return true;
  } catch {
    return true;
  }
}

export function setSoundEnabled(enabled: boolean): void {
  try {
    localStorage.setItem(SOUND_PREF_KEY, enabled ? '1' : '0');
  } catch {
    // Ignore storage errors
  }
}

function getAudioContext(): AudioContext | null {
  if (typeof window === 'undefined') return null;
  const Ctx = window.AudioContext || (window as any).webkitAudioContext;
  if (!Ctx) return null;
  if (!audioCtx) {
    audioCtx = new Ctx();
  }
  if (audioCtx.state === 'suspended') {
    audioCtx.resume().catch(() => {});
  }
  return audioCtx;
}

export function unlockAudio(): void {
  getAudioContext();
}

function getWhiteNoiseBuffer(ctx: AudioContext): AudioBuffer {
  if (noiseBuffer && noiseBuffer.sampleRate === ctx.sampleRate) {
    return noiseBuffer;
  }
  const length = Math.floor(ctx.sampleRate * 0.5);
  const buffer = ctx.createBuffer(1, length, ctx.sampleRate);
  const data = buffer.getChannelData(0);
  for (let i = 0; i < length; i++) {
    data[i] = Math.random() * 2 - 1;
  }
  noiseBuffer = buffer;
  return buffer;
}

/**
 * Single crisp clay poker chip clink at `startTime`.
 */
function triggerChipClink(
  ctx: AudioContext,
  startTime: number,
  pitchMult = 1.0,
  volume = 0.22
): void {
  // Primary ceramic/clay body resonance
  const osc1 = ctx.createOscillator();
  const osc2 = ctx.createOscillator();
  const gain = ctx.createGain();
  const filter = ctx.createBiquadFilter();

  filter.type = 'bandpass';
  filter.frequency.setValueAtTime(3400 * pitchMult, startTime);
  filter.Q.setValueAtTime(2.8, startTime);

  osc1.type = 'triangle';
  osc1.frequency.setValueAtTime(2950 * pitchMult, startTime);
  osc1.frequency.exponentialRampToValueAtTime(2300 * pitchMult, startTime + 0.045);

  osc2.type = 'sine';
  osc2.frequency.setValueAtTime(5120 * pitchMult, startTime);
  osc2.frequency.exponentialRampToValueAtTime(4200 * pitchMult, startTime + 0.035);

  gain.gain.setValueAtTime(0.0001, startTime);
  gain.gain.linearRampToValueAtTime(volume, startTime + 0.003);
  gain.gain.exponentialRampToValueAtTime(0.0001, startTime + 0.065);

  osc1.connect(filter);
  osc2.connect(filter);
  filter.connect(gain);
  gain.connect(ctx.destination);

  osc1.start(startTime);
  osc2.start(startTime);
  osc1.stop(startTime + 0.07);
  osc2.stop(startTime + 0.07);

  // Subtle hard click transient
  const noise = ctx.createBufferSource();
  noise.buffer = getWhiteNoiseBuffer(ctx);
  const hp = ctx.createBiquadFilter();
  hp.type = 'highpass';
  hp.frequency.setValueAtTime(2600, startTime);
  const nGain = ctx.createGain();
  nGain.gain.setValueAtTime(volume * 0.45, startTime);
  nGain.gain.exponentialRampToValueAtTime(0.0001, startTime + 0.018);

  noise.connect(hp);
  hp.connect(nGain);
  nGain.connect(ctx.destination);
  noise.start(startTime);
  noise.stop(startTime + 0.022);
}

/**
 * Crisp card flick / snap onto felt at `startTime`.
 */
function triggerCardFlick(ctx: AudioContext, startTime: number, volume = 0.2): void {
  const noise = ctx.createBufferSource();
  noise.buffer = getWhiteNoiseBuffer(ctx);

  const bp = ctx.createBiquadFilter();
  bp.type = 'bandpass';
  bp.frequency.setValueAtTime(2800, startTime);
  bp.frequency.exponentialRampToValueAtTime(1100, startTime + 0.065);
  bp.Q.setValueAtTime(1.4, startTime);

  const gain = ctx.createGain();
  gain.gain.setValueAtTime(0.0001, startTime);
  gain.gain.linearRampToValueAtTime(volume, startTime + 0.006);
  gain.gain.exponentialRampToValueAtTime(0.0001, startTime + 0.072);

  noise.connect(bp);
  bp.connect(gain);
  gain.connect(ctx.destination);

  noise.start(startTime);
  noise.stop(startTime + 0.08);
}

/**
 * Soft muffled wooden felt-table knock at `startTime`.
 */
function triggerTableKnock(ctx: AudioContext, startTime: number, freq = 155, volume = 0.26): void {
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();

  osc.type = 'triangle';
  osc.frequency.setValueAtTime(freq, startTime);
  osc.frequency.exponentialRampToValueAtTime(62, startTime + 0.065);

  gain.gain.setValueAtTime(0.0001, startTime);
  gain.gain.linearRampToValueAtTime(volume, startTime + 0.004);
  gain.gain.exponentialRampToValueAtTime(0.0001, startTime + 0.075);

  osc.connect(gain);
  gain.connect(ctx.destination);

  osc.start(startTime);
  osc.stop(startTime + 0.08);
}

/** Fold: soft papery card slide / muck across the felt */
export function playFoldSound(): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;

  const noise = ctx.createBufferSource();
  noise.buffer = getWhiteNoiseBuffer(ctx);

  const bp = ctx.createBiquadFilter();
  bp.type = 'bandpass';
  bp.frequency.setValueAtTime(1950, now);
  bp.frequency.exponentialRampToValueAtTime(520, now + 0.12);
  bp.Q.setValueAtTime(1.1, now);

  const gain = ctx.createGain();
  gain.gain.setValueAtTime(0.0001, now);
  gain.gain.linearRampToValueAtTime(0.18, now + 0.015);
  gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.13);

  noise.connect(bp);
  bp.connect(gain);
  gain.connect(ctx.destination);

  noise.start(now);
  noise.stop(now + 0.14);
}

/** Check: clean double tap on the poker table */
export function playCheckSound(): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;
  triggerTableKnock(ctx, now, 168, 0.24);
  triggerTableKnock(ctx, now + 0.095, 146, 0.2);
}

/** Call / Limp: crisp pair of clay chips dropped into the pot */
export function playCallSound(): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;
  triggerChipClink(ctx, now, 1.0, 0.2);
  triggerChipClink(ctx, now + 0.052, 1.12, 0.16);
}

/** Post SB/BB/Straddle: single light chip drop */
export function playPostBlindSound(): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  triggerChipClink(ctx, ctx.currentTime, 0.96, 0.15);
}

/** Bet / Raise / All-In: layered multi-chip push cascade */
export function playBetRaiseSound(intensity: 'bet' | 'raise' | 'all-in' = 'bet'): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;

  if (intensity === 'all-in') {
    const offsets = [0, 0.036, 0.072, 0.11, 0.152, 0.195];
    const pitches = [0.92, 1.04, 1.15, 0.98, 1.18, 1.08];
    offsets.forEach((off, i) => {
      triggerChipClink(ctx, now + off, pitches[i], 0.22 - i * 0.015);
    });
    return;
  }

  if (intensity === 'raise') {
    triggerChipClink(ctx, now, 0.95, 0.22);
    triggerChipClink(ctx, now + 0.04, 1.08, 0.2);
    triggerChipClink(ctx, now + 0.082, 1.18, 0.19);
    triggerChipClink(ctx, now + 0.125, 1.03, 0.15);
    return;
  }

  // Standard bet: 3-chip splash
  triggerChipClink(ctx, now, 0.97, 0.21);
  triggerChipClink(ctx, now + 0.042, 1.1, 0.18);
  triggerChipClink(ctx, now + 0.086, 1.04, 0.15);
}

/** Deal Flop (3 quick card snaps) or Turn/River (1 crisp snap) */
export function playDealCardsSound(cardCount: number): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;
  const count = Math.max(1, Math.min(3, cardCount));
  for (let i = 0; i < count; i++) {
    triggerCardFlick(ctx, now + i * 0.068, 0.21 - i * 0.02);
  }
}

/** Showdown: crisp dual card flip reveal */
export function playShowdownSound(): void {
  const ctx = getAudioContext();
  if (!ctx) return;
  const now = ctx.currentTime;
  triggerCardFlick(ctx, now, 0.19);
  triggerCardFlick(ctx, now + 0.075, 0.17);
}

/**
 * Plays the appropriate poker audio cue for a Replayer action step.
 */
export function playActionSound(action: HandAction | null | undefined): void {
  if (!action) return;

  if (action.playerName === 'Dealer') {
    if (action.street === 'flop') {
      playDealCardsSound(3);
    } else {
      playDealCardsSound(1);
    }
    return;
  }

  switch (action.actionType) {
    case 'fold':
      playFoldSound();
      break;
    case 'check':
      playCheckSound();
      break;
    case 'call':
      playCallSound();
      break;
    case 'bet':
      playBetRaiseSound(action.isAllIn ? 'all-in' : 'bet');
      break;
    case 'raise':
      playBetRaiseSound(action.isAllIn ? 'all-in' : 'raise');
      break;
    case 'all-in':
      playBetRaiseSound('all-in');
      break;
    case 'showdown':
      playShowdownSound();
      break;
    case 'post_sb':
    case 'post_bb':
    case 'post_straddle':
      playPostBlindSound();
      break;
    default:
      break;
  }
}
