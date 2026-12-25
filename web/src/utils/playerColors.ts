import { Player } from '../types/poker';

export const POSITION_COLORS: Record<string, string> = {
  BTN: '#F97316',  // Vibrant Burnt Orange (exact match to user screenshot)
  CO:  '#38BDF8',  // Sky Blue
  HJ:  '#A855F7',  // Vibrant Purple
  LJ:  '#EC4899',  // Rose / Pink
  UTG: '#10B981',  // Emerald Green
  'UTG+1': '#06B6D4', // Cyan
  'UTG+2': '#14B8A6', // Teal
  SB:  '#F59E0B',  // Amber / Warm Gold
  BB:  '#EF4444',  // Crimson Red
};

export const SEAT_INDEX_PALETTE = [
  '#F97316', // Orange
  '#38BDF8', // Sky Blue
  '#A855F7', // Purple
  '#10B981', // Emerald
  '#F59E0B', // Amber
  '#EC4899', // Pink
  '#06B6D4', // Cyan
  '#EF4444', // Red
  '#14B8A6', // Teal
];

/**
 * Returns a unique, vibrant coordinating color for a player.
 * Position-based so each table seat has an instantly recognizable color theme.
 */
export function getPlayerColor(player: Player, seatIndex: number = 0): string {
  if (player.avatarColor) {
    return player.avatarColor;
  }
  if (player.position && POSITION_COLORS[player.position]) {
    return POSITION_COLORS[player.position];
  }
  return SEAT_INDEX_PALETTE[seatIndex % SEAT_INDEX_PALETTE.length];
}

const GENERIC_POSITION_OR_SEAT_NAME_REGEX =
  /^(utg\s*\+?\s*[12]?|ep\d*|mp\d*|lj|lojack|hj|hijack|co|cutoff|btn|bu|button|dealer|sb|bb|str|straddle|villain\s*\d*|player\s*\d*|seat\s*\d+|unknown)$/i;

/**
 * Returns true if a player's name is just a generic position label, alias, or seat number.
 */
export function isGenericPositionName(name?: string | null): boolean {
  const clean = (name || '').trim();
  if (!clean) return true;
  return GENERIC_POSITION_OR_SEAT_NAME_REGEX.test(clean);
}

/**
 * Returns 'YOU' for Hero, or the custom player name ONLY if it is a real custom name
 * (not a generic position label/alias or Seat N). Returns null otherwise.
 */
export function getCustomPlayerDisplayName(player: Player): string | null {
  if (player.isHero) return 'YOU';
  const clean = (player.name || '').trim();
  if (!clean) return null;
  if (clean.toUpperCase() === (player.position || '').toUpperCase()) return null;
  if (isGenericPositionName(clean)) return null;
  return clean;
}

/**
 * Clean single display label: "HJ" for generic position villains, "CO · Mike" for custom names, "BTN · YOU" for Hero.
 */
export function formatPlayerLabel(player: Player): string {
  const custom = getCustomPlayerDisplayName(player);
  return custom ? `${player.position} · ${custom}` : player.position;
}
