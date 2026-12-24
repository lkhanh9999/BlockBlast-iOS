import { BlockColor, COLOR_PALETTE } from '../game/types';

interface TileGlyphProps {
  color: BlockColor;
  isGhost?: boolean;
  isHighlighted?: boolean;
  isHint?: boolean;
  mini?: boolean;
}

export function TileGlyph({
  color,
  isGhost = false,
  isHighlighted = false,
  isHint = false,
  mini = false,
}: TileGlyphProps) {
  const spec = COLOR_PALETTE[color];
  const radius = mini ? 'rounded-[3px]' : 'rounded-[6px]';

  return (
    <div
      className={`w-full h-full relative ${radius} pointer-events-none ${
        isHint
          ? 'bb-hint-cell z-20'
          : isGhost
          ? 'opacity-[0.44] scale-[0.94]'
          : ''
      } ${isHighlighted && !isHint ? 'scale-[1.03] z-10' : ''}`}
      style={{
        background: `linear-gradient(135deg, ${spec.top} 0%, ${spec.bottom} 100%)`,
        boxShadow: isHint
          ? undefined
          : isHighlighted
          ? '0 0 12px rgba(78, 242, 255, 0.85), inset 0 0 0 1.5px rgba(78, 242, 255, 0.9)'
          : `inset 0 0 0 ${mini ? '1px' : '1.5px'} rgba(255,255,255,0.28), inset -1px -1px 0 rgba(0,0,0,0.25)`,
      }}
    >
      <div
        className={`absolute inset-[2px] ${mini ? 'rounded-[1.5px]' : 'rounded-[4px]'}`}
        style={{
          background: `linear-gradient(180deg, rgba(255,255,255,${
            isHighlighted || isHint ? 0.65 : 0.42
          }) 0%, rgba(255,255,255,0) 44%)`,
        }}
      />
    </div>
  );
}
