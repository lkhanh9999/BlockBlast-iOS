export const DEFAULT_ROWS = 8;
export const DEFAULT_COLS = 8;
export const MIN_GRID_DIM = 5;
export const MAX_GRID_DIM = 12;
export const BOARD_GAP = 4;
export const TOUCH_FINGER_OFFSET_Y = 88;

export interface GridConfig {
  rows: number;
  cols: number;
}

export enum BlockColor {
  Red = 0,
  Orange = 1,
  Yellow = 2,
  Green = 3,
  Cyan = 4,
  Blue = 5,
  Purple = 6,
}

export const ALL_BLOCK_COLORS: readonly BlockColor[] = [
  BlockColor.Red,
  BlockColor.Orange,
  BlockColor.Yellow,
  BlockColor.Green,
  BlockColor.Cyan,
  BlockColor.Blue,
  BlockColor.Purple,
];

export interface ColorSpec {
  top: string;
  bottom: string;
  flat: string;
}

export const COLOR_PALETTE: Record<BlockColor, ColorSpec> = {
  [BlockColor.Red]: { top: '#FF5E6C', bottom: '#D92638', flat: '#FF5E6C' },
  [BlockColor.Orange]: { top: '#FFA033', bottom: '#E66A00', flat: '#FFA033' },
  [BlockColor.Yellow]: { top: '#FFE047', bottom: '#E0A800', flat: '#FFE047' },
  [BlockColor.Green]: { top: '#4CD964', bottom: '#1E9E35', flat: '#4CD964' },
  [BlockColor.Cyan]: { top: '#32D7FF', bottom: '#0095CC', flat: '#32D7FF' },
  [BlockColor.Blue]: { top: '#4B8BFF', bottom: '#1C54D4', flat: '#4B8BFF' },
  [BlockColor.Purple]: { top: '#C06CFF', bottom: '#8429D6', flat: '#C06CFF' },
};

export interface BlockPiece {
  shape: number[][];
  color: BlockColor;
}

export interface GridPos {
  r: number;
  c: number;
}

export interface HintMove {
  slot: number;
  row: number;
  col: number;
  clearsLines: number;
}

export type ParticleKind = 'circle' | 'sparkle' | 'square';

export interface SavedState {
  board: (number | null)[][];
  tray: (BlockPiece | null)[];
  score: number;
  combo: number;
  movesWithoutClear: number;
  rows?: number;
  cols?: number;
}

export type BoardCellRenderState =
  | { kind: 'empty' }
  | { kind: 'filled'; color: BlockColor; highlighted: boolean }
  | { kind: 'ghost'; color: BlockColor; highlighted: boolean; isHint?: boolean };

export const SHAPES: readonly number[][][] = [
  [[1]],
  [[1, 1]],
  [[1], [1]],
  [[1, 1, 1]],
  [[1], [1], [1]],
  [[1, 1, 1, 1]],
  [[1], [1], [1], [1]],
  [[1, 1, 1, 1, 1]],
  [[1], [1], [1], [1], [1]],
  [
    [1, 1],
    [1, 1],
  ],
  [
    [1, 1, 1],
    [1, 1, 1],
    [1, 1, 1],
  ],
  [
    [1, 1, 1],
    [1, 1, 1],
  ],
  [
    [1, 1],
    [1, 1],
    [1, 1],
  ],
  [
    [1, 0],
    [1, 1],
  ],
  [
    [0, 1],
    [1, 1],
  ],
  [
    [1, 1],
    [1, 0],
  ],
  [
    [1, 1],
    [0, 1],
  ],
  [
    [1, 0, 0],
    [1, 0, 0],
    [1, 1, 1],
  ],
  [
    [0, 0, 1],
    [0, 0, 1],
    [1, 1, 1],
  ],
  [
    [1, 1, 1],
    [1, 0, 0],
    [1, 0, 0],
  ],
  [
    [1, 1, 1],
    [0, 0, 1],
    [0, 0, 1],
  ],
  [
    [1, 0],
    [1, 0],
    [1, 1],
  ],
  [
    [0, 1],
    [0, 1],
    [1, 1],
  ],
  [
    [1, 1, 1],
    [1, 0, 0],
  ],
  [
    [1, 1, 1],
    [0, 0, 1],
  ],
  [
    [1, 1, 1],
    [0, 1, 0],
  ],
  [
    [0, 1, 0],
    [1, 1, 1],
  ],
  [
    [1, 0],
    [1, 1],
    [1, 0],
  ],
  [
    [0, 1],
    [1, 1],
    [0, 1],
  ],
  [
    [1, 1, 0],
    [0, 1, 1],
  ],
  [
    [0, 1, 1],
    [1, 1, 0],
  ],
  [
    [1, 0],
    [1, 1],
    [0, 1],
  ],
  [
    [0, 1],
    [1, 1],
    [1, 0],
  ],
];
