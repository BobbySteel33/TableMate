import React from 'react';
import { Card, Suit, Rank } from '../types/poker';

interface CardViewProps {
  card?: Card | null;
  isUnknown?: boolean;
  isFaceDown?: boolean;
  size?: 'xs' | 'sm' | 'md' | 'lg' | 'xl';
  fourColorDeck?: boolean;
  className?: string;
  glow?: boolean;
}

export const SUIT_SYMBOLS: Record<Suit, string> = {
  s: '♠',
  h: '♥',
  d: '♦',
  c: '♣'
};

export const CardView: React.FC<CardViewProps> = ({
  card,
  isUnknown = false,
  isFaceDown = false,
  size = 'md',
  fourColorDeck = true,
  className = '',
  glow = false
}) => {
  // Size classes with standard poker card aspect ratios (~1.4 : 1)
  // Using explicit pixel height values to avoid missing Tailwind classes (h-13, h-17, h-23, h-28 do not exist by default)
  const sizeClasses = {
    xs: 'w-[33px] h-[45px] text-[11px] rounded-[5px] border-[1.5px] overflow-hidden p-0.5',
    sm: 'w-[40px] h-[56px] text-[13px] rounded-md border-[1.5px] overflow-hidden p-1',
    md: 'w-[48px] h-[68px] text-sm rounded-lg border-2 overflow-hidden p-1',
    lg: 'w-[64px] h-[90px] text-base rounded-lg border-2 overflow-hidden p-1.5',
    xl: 'w-[80px] h-[112px] text-lg rounded-xl border-2 overflow-hidden p-2'
  }[size];

  // If face-down opponent hole card: sleek generic navy crosshatch poker card back with subtle inner frame (no '?')
  if (isFaceDown) {
    return (
      <div
        className={`inline-flex items-center justify-center select-none shadow-md box-border
          bg-[#0F1E3A] border-[#334E7B] ${sizeClasses} ${className}`}
      >
        <div
          className="w-full h-full rounded-[3px] border border-[#4E6FA3]/55 overflow-hidden relative"
          style={{
            backgroundColor: '#102140',
            backgroundImage:
              'repeating-linear-gradient(45deg, rgba(147, 197, 253, 0.14) 0px, rgba(147, 197, 253, 0.14) 1px, transparent 1px, transparent 5px), repeating-linear-gradient(-45deg, rgba(147, 197, 253, 0.14) 0px, rgba(147, 197, 253, 0.14) 1px, transparent 1px, transparent 5px)'
          }}
        >
          <div className="absolute inset-[2px] rounded-[2px] border border-[#60A5FA]/20 pointer-events-none" />
        </div>
      </div>
    );
  }

  // Undealt community board slot / empty placeholder: clean dark card outline (no '?' marks)
  if (isUnknown || !card) {
    return (
      <div
        className={`inline-flex items-center justify-center select-none box-border
          bg-[#0E1118]/70 border-dashed border-[#2C3447] shadow-inner ${sizeClasses} ${className}`}
      >
        <div className="w-full h-full rounded-[3px] border border-white/[0.04]" />
      </div>
    );
  }

  // Suit colors
  let suitColorClass = 'text-gray-900';
  if (fourColorDeck) {
    switch (card.suit) {
      case 's':
        suitColorClass = 'text-slate-900'; // black
        break;
      case 'h':
        suitColorClass = 'text-red-600'; // red
        break;
      case 'd':
        suitColorClass = 'text-blue-600'; // blue
        break;
      case 'c':
        suitColorClass = 'text-emerald-700'; // green
        break;
    }
  } else {
    // Standard 2-color
    if (card.suit === 'h' || card.suit === 'd') {
      suitColorClass = 'text-red-600';
    } else {
      suitColorClass = 'text-slate-900';
    }
  }

  const symbol = SUIT_SYMBOLS[card.suit];
  const rankDisplay = card.rank === 'T' ? '10' : card.rank;

  // For compact xs cards (top bar, library rows), clean high-contrast rank + bold center suit
  if (size === 'xs') {
    return (
      <div
        className={`inline-flex flex-col justify-between bg-white border-slate-300 font-black select-none shadow-sm transition-transform box-border
          ${sizeClasses} ${suitColorClass} ${glow ? 'ring-2 ring-primary ring-offset-1 ring-offset-bg-main shadow-primary/30' : ''} ${className}`}
        title={`${card.rank} of ${card.suit}`}
      >
        <div className="flex justify-between items-center leading-none px-0.5 pt-0.5 tracking-tight">
          <span className="font-sans font-black text-[13px]">{rankDisplay}</span>
          <span className="text-[11px] font-bold">{symbol}</span>
        </div>
        <div className="flex justify-center items-center my-auto leading-none text-[16px] pb-0.5">
          <span>{symbol}</span>
        </div>
      </div>
    );
  }

  return (
    <div
      className={`inline-flex flex-col justify-between bg-white border-slate-300 font-extrabold select-none shadow-md transition-transform box-border
        ${sizeClasses} ${suitColorClass} ${glow ? 'ring-2 ring-primary ring-offset-1 ring-offset-bg-main shadow-primary/30' : ''} ${className}`}
      title={`${card.rank} of ${card.suit}`}
    >
      {/* Top Corner */}
      <div className="flex justify-between items-start leading-none tracking-tight">
        <span className="font-sans font-black">{rankDisplay}</span>
        <span className="text-[0.85em] font-bold">{symbol}</span>
      </div>

      {/* Center Suit */}
      <div className="flex justify-center items-center my-auto leading-none text-[1.3em]">
        <span>{symbol}</span>
      </div>

      {/* Bottom Inverted Corner */}
      <div className="flex justify-between items-end leading-none rotate-180 tracking-tight">
        <span className="font-sans font-black">{rankDisplay}</span>
        <span className="text-[0.85em] font-bold">{symbol}</span>
      </div>
    </div>
  );
};
