import { Card, HandAction, HandRecord, Street } from '../types/poker';

const SUIT_SYMBOL: Record<string, string> = {
  s: '♠',
  h: '♥',
  d: '♦',
  c: '♣'
};

export function formatCardPretty(card: Card): string {
  return `${card.rank}${SUIT_SYMBOL[card.suit] || card.suit}`;
}

export function prettifyDealDescription(description: string): string {
  // Replace bracketed ASCII cards like [Ks 9d 4c] with clean suit symbols: K♠ 9♦ 4♣
  return description
    .replace(/\[([^\]]+)\]/g, (_match, inner: string) =>
      inner
        .trim()
        .split(/\s+/)
        .map(tok =>
          tok.replace(/^([2-9TJQKA10]+)([shdc])$/i, (_m, r: string, s: string) => {
            return `${r.toUpperCase()}${SUIT_SYMBOL[s.toLowerCase()] || s}`;
          })
        )
        .join(' ')
    )
    .replace(/:\s*/, ' · ');
}

/**
 * Ensures every dealt postflop street (flop, turn, river) has its own dedicated
 * Dealer deal step immediately before the first player action (or showdown) on
 * that street, so stepping through a hand shows the new board card(s) on their
 * own click before the first action on that street.
 */
export function ensureStreetDealActions(hand: HandRecord): {
  actions: HandAction[];
  changed: boolean;
} {
  const out: HandAction[] = hand.actions.map(a => ({ ...a }));
  let changed = false;
  const bb = hand.bigBlind || 2;

  const flopCards: Card[] | null =
    hand.flop && hand.flop.length === 3
      ? [...hand.flop]
      : hand.board && hand.board.length >= 3
      ? hand.board.slice(0, 3)
      : null;

  const turnCard: Card | null =
    hand.turn || (hand.board && hand.board.length >= 4 ? hand.board[3] : null);

  const riverCard: Card | null =
    hand.river || (hand.board && hand.board.length >= 5 ? hand.board[4] : null);

  const streetConfigs: {
    street: 'flop' | 'turn' | 'river';
    label: string;
    cards: Card[] | null;
    laterStreets: Street[];
  }[] = [
    {
      street: 'flop',
      label: 'Flop dealt',
      cards: flopCards,
      laterStreets: ['turn', 'river']
    },
    {
      street: 'turn',
      label: 'Turn dealt',
      cards: turnCard ? [turnCard] : null,
      laterStreets: ['river']
    },
    {
      street: 'river',
      label: 'River dealt',
      cards: riverCard ? [riverCard] : null,
      laterStreets: []
    }
  ];

  for (const cfg of streetConfigs) {
    const firstIdx = out.findIndex(a => a.street === cfg.street);

    if (firstIdx >= 0) {
      const firstAct = out[firstIdx];
      if (firstAct.playerName === 'Dealer') {
        // Already has a Dealer step for this street — ensure playerSeat doesn't collide with Hero
        if (firstAct.playerSeat !== -1) {
          out[firstIdx] = { ...firstAct, playerSeat: -1 };
          changed = true;
        }
        continue;
      }

      // Insert a dedicated Dealer deal step right BEFORE the first action on this street
      const potBefore =
        firstIdx > 0
          ? out[firstIdx - 1].potAfter
          : hand.totalPot || bb * 1.5;

      const cardText = cfg.cards ? cfg.cards.map(formatCardPretty).join(' ') : '';
      const dealAction: HandAction = {
        id: `act_deal_${cfg.street}_${hand.id}`,
        street: cfg.street,
        playerSeat: -1,
        playerPosition: hand.heroPosition,
        playerName: 'Dealer',
        actionType: 'check',
        amount: 0,
        amountBB: 0,
        potAfter: potBefore,
        potAfterBB: Math.round((potBefore / bb) * 10) / 10,
        isHero: false,
        description: cardText ? `${cfg.label} · ${cardText}` : cfg.label
      };

      out.splice(firstIdx, 0, dealAction);
      changed = true;
    } else if (cfg.cards && cfg.cards.length > 0) {
      // Street has board card(s) (e.g. all-in runout) even though no betting actions occurred on it
      const laterIdx =
        cfg.laterStreets.length > 0
          ? out.findIndex(a => cfg.laterStreets.includes(a.street))
          : out.findIndex(a => a.actionType === 'showdown');
      const insertIdx = laterIdx >= 0 ? laterIdx : out.length;
      const potBefore =
        insertIdx > 0
          ? out[insertIdx - 1].potAfter
          : hand.totalPot || bb * 1.5;

      const cardText = cfg.cards.map(formatCardPretty).join(' ');
      const dealAction: HandAction = {
        id: `act_deal_${cfg.street}_${hand.id}`,
        street: cfg.street,
        playerSeat: -1,
        playerPosition: hand.heroPosition,
        playerName: 'Dealer',
        actionType: 'check',
        amount: 0,
        amountBB: 0,
        potAfter: potBefore,
        potAfterBB: Math.round((potBefore / bb) * 10) / 10,
        isHero: false,
        description: `${cfg.label} · ${cardText}`
      };

      out.splice(insertIdx, 0, dealAction);
      changed = true;
    }
  }

  return { actions: out, changed };
}
