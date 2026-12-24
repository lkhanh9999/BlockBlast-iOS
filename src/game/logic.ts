import {
  ALL_BLOCK_COLORS,
  BlockColor,
  BlockPiece,
  BOARD_GAP,
  DEFAULT_COLS,
  DEFAULT_ROWS,
  GridConfig,
  HintMove,
  MAX_GRID_DIM,
  MIN_GRID_DIM,
  SavedState,
  SHAPES,
} from './types';

const KEY_BEST = 'bb_best';
const KEY_SOUND = 'bb_sound';
const KEY_STATE = 'bb_state';
const KEY_GRID_CONFIG = 'bb_grid_config';

export function clampGridDim(val: number): number {
  if (!Number.isFinite(val)) return DEFAULT_ROWS;
  return Math.max(MIN_GRID_DIM, Math.min(MAX_GRID_DIM, Math.round(val)));
}

export function createEmptyBoard(rows: number, cols: number): (BlockColor | null)[][] {
  return Array.from({ length: rows }, () =>
    Array.from({ length: cols }, () => null)
  );
}

export function randomPiece(boardRows: number, boardCols: number): BlockPiece {
  const fitting = SHAPES.filter(
    (s) => s.length <= boardRows && (s[0]?.length ?? 0) <= boardCols
  );
  const pool = fitting.length > 0 ? fitting : SHAPES;
  const shape = pool[Math.floor(Math.random() * pool.length)] ?? [[1]];
  const color =
    ALL_BLOCK_COLORS[Math.floor(Math.random() * ALL_BLOCK_COLORS.length)] ??
    BlockColor.Blue;
  return { shape: shape.map((row) => [...row]), color };
}

export function canPlace(
  board: (BlockColor | null)[][],
  shape: number[][],
  startR: number,
  startC: number
): boolean {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;
  const rows = shape.length;
  const cols = shape[0]?.length ?? 0;
  if (
    startR < 0 ||
    startC < 0 ||
    startR + rows > boardRows ||
    startC + cols > boardCols
  ) {
    return false;
  }
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      if (shape[r][c] === 1 && board[startR + r][startC + c] !== null) {
        return false;
      }
    }
  }
  return true;
}

export function canPlaceAnywhere(
  board: (BlockColor | null)[][],
  shape: number[][]
): boolean {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;
  const rows = shape.length;
  const cols = shape[0]?.length ?? 0;
  if (rows > boardRows || cols > boardCols) return false;
  for (let r = 0; r <= boardRows - rows; r++) {
    for (let c = 0; c <= boardCols - cols; c++) {
      if (canPlace(board, shape, r, c)) return true;
    }
  }
  return false;
}

export function spawnTray(board: (BlockColor | null)[][]): BlockPiece[] {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;
  for (let attempt = 0; attempt < 15; attempt++) {
    const candidate = [
      randomPiece(boardRows, boardCols),
      randomPiece(boardRows, boardCols),
      randomPiece(boardRows, boardCols),
    ];
    if (candidate.some((piece) => canPlaceAnywhere(board, piece.shape))) {
      return candidate;
    }
  }
  return [
    randomPiece(boardRows, boardCols),
    randomPiece(boardRows, boardCols),
    randomPiece(boardRows, boardCols),
  ];
}

export function checkGameOver(
  board: (BlockColor | null)[][],
  tray: (BlockPiece | null)[]
): boolean {
  return tray.every((piece) => {
    if (!piece) return true;
    return !canPlaceAnywhere(board, piece.shape);
  });
}

export function potentialClears(
  board: (BlockColor | null)[][],
  shape: number[][],
  startR: number,
  startC: number
): { rows: number[]; cols: number[] } {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;
  const rows = shape.length;
  const cols = shape[0]?.length ?? 0;

  const filled = (r: number, c: number): boolean => {
    if (board[r][c] !== null) return true;
    const lr = r - startR;
    const lc = c - startC;
    return lr >= 0 && lr < rows && lc >= 0 && lc < cols && shape[lr][lc] === 1;
  };

  const fullRows: number[] = [];
  for (let r = 0; r < boardRows; r++) {
    let all = true;
    for (let c = 0; c < boardCols; c++) {
      if (!filled(r, c)) {
        all = false;
        break;
      }
    }
    if (all) fullRows.push(r);
  }

  const fullCols: number[] = [];
  for (let c = 0; c < boardCols; c++) {
    let all = true;
    for (let r = 0; r < boardRows; r++) {
      if (!filled(r, c)) {
        all = false;
        break;
      }
    }
    if (all) fullCols.push(c);
  }

  return { rows: fullRows, cols: fullCols };
}

export function evaluateNearGameOver(
  board: (BlockColor | null)[][],
  tray: (BlockPiece | null)[]
): boolean {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;
  const totalCells = boardRows * boardCols;
  if (totalCells === 0) return false;

  let filledCells = 0;
  for (let r = 0; r < boardRows; r++) {
    for (let c = 0; c < boardCols; c++) {
      if (board[r][c] !== null) filledCells++;
    }
  }

  let activePieces = 0;
  let blockedPieces = 0;
  let totalPlacements = 0;

  for (const piece of tray) {
    if (!piece) continue;
    activePieces++;
    const pRows = piece.shape.length;
    const pCols = piece.shape[0]?.length ?? 0;
    let piecePlacements = 0;
    for (let r = 0; r <= boardRows - pRows; r++) {
      for (let c = 0; c <= boardCols - pCols; c++) {
        if (canPlace(board, piece.shape, r, c)) {
          piecePlacements++;
          totalPlacements++;
        }
      }
    }
    if (piecePlacements === 0) blockedPieces++;
  }

  if (activePieces === 0 || totalPlacements === 0) return false;
  if (blockedPieces > 0) return true;
  if (totalPlacements <= 6) return true;
  return filledCells / totalCells >= 0.72;
}

export function findBestHint(
  board: (BlockColor | null)[][],
  tray: (BlockPiece | null)[]
): HintMove | null {
  const boardRows = board.length;
  const boardCols = board[0]?.length ?? 0;

  let bestMove: HintMove | null = null;
  let bestScore = -Infinity;

  for (let slot = 0; slot < tray.length; slot++) {
    const piece = tray[slot];
    if (!piece) continue;
    const pRows = piece.shape.length;
    const pCols = piece.shape[0]?.length ?? 0;
    let pieceBlockCount = 0;
    for (let pr = 0; pr < pRows; pr++) {
      for (let pc = 0; pc < pCols; pc++) {
        if (piece.shape[pr][pc] === 1) pieceBlockCount++;
      }
    }

    for (let startR = 0; startR <= boardRows - pRows; startR++) {
      for (let startC = 0; startC <= boardCols - pCols; startC++) {
        if (!canPlace(board, piece.shape, startR, startC)) continue;

        // Simulate board state
        const sim: (BlockColor | null)[][] = board.map((row) => [...row]);
        let adjacencyScore = 0;
        for (let pr = 0; pr < pRows; pr++) {
          for (let pc = 0; pc < pCols; pc++) {
            if (piece.shape[pr][pc] !== 1) continue;
            const rr = startR + pr;
            const cc = startC + pc;
            sim[rr][cc] = piece.color;
            // Reward touching borders or existing blocks for tighter packing
            const dirs: [number, number][] = [
              [-1, 0],
              [1, 0],
              [0, -1],
              [0, 1],
            ];
            for (const [dr, dc] of dirs) {
              const nr = rr + dr;
              const nc = cc + dc;
              if (nr < 0 || nr >= boardRows || nc < 0 || nc >= boardCols) {
                adjacencyScore += 1.4;
              } else if (board[nr][nc] !== null) {
                adjacencyScore += 2.0;
              }
            }
          }
        }

        // Detect clears on sim
        const fullRows: number[] = [];
        for (let r = 0; r < boardRows; r++) {
          if (sim[r].every((v) => v !== null)) fullRows.push(r);
        }
        const fullCols: number[] = [];
        for (let c = 0; c < boardCols; c++) {
          let all = true;
          for (let r = 0; r < boardRows; r++) {
            if (sim[r][c] === null) {
              all = false;
              break;
            }
          }
          if (all) fullCols.push(c);
        }
        const clearsLines = fullRows.length + fullCols.length;

        for (const r of fullRows) {
          for (let c = 0; c < boardCols; c++) sim[r][c] = null;
        }
        for (const c of fullCols) {
          for (let r = 0; r < boardRows; r++) sim[r][c] = null;
        }

        // Check how many remaining tray pieces can still be placed
        let playableOthers = 0;
        let otherPiecesCount = 0;
        for (let o = 0; o < tray.length; o++) {
          if (o === slot || !tray[o]) continue;
          otherPiecesCount++;
          if (canPlaceAnywhere(sim, tray[o]!.shape)) playableOthers++;
        }

        // Penalize isolated single-cell holes
        let isolatedHoles = 0;
        for (let r = 0; r < boardRows; r++) {
          for (let c = 0; c < boardCols; c++) {
            if (sim[r][c] !== null) continue;
            const blockedTop = r === 0 || sim[r - 1][c] !== null;
            const blockedBottom = r === boardRows - 1 || sim[r + 1][c] !== null;
            const blockedLeft = c === 0 || sim[r][c - 1] !== null;
            const blockedRight = c === boardCols - 1 || sim[r][c + 1] !== null;
            if (blockedTop && blockedBottom && blockedLeft && blockedRight) {
              isolatedHoles++;
            }
          }
        }

        const keepsAliveBonus =
          otherPiecesCount === 0
            ? 25
            : playableOthers === otherPiecesCount
            ? 45
            : playableOthers > 0
            ? 20
            : -120;

        const score =
          clearsLines * 100 +
          (clearsLines >= 2 ? 40 * clearsLines : 0) +
          keepsAliveBonus +
          adjacencyScore * 2.2 +
          pieceBlockCount * 2.5 -
          isolatedHoles * 14;

        if (score > bestScore) {
          bestScore = score;
          bestMove = { slot, row: startR, col: startC, clearsLines };
        }
      }
    }
  }

  return bestMove;
}

export function miniSizeForPiece(piece: BlockPiece): number {
  const rows = piece.shape.length;
  const cols = piece.shape[0]?.length ?? 0;
  return Math.max(rows, cols) >= 4 ? 13 : 16;
}

export function miniScaleForPiece(piece: BlockPiece, cellSize: number): number {
  const miniSize = miniSizeForPiece(piece);
  const miniStep = miniSize + 2;
  const fullStep = cellSize + BOARD_GAP;
  return fullStep > 0 ? miniStep / fullStep : 0.4;
}

export function loadBestScore(): number {
  try {
    const raw = localStorage.getItem(KEY_BEST);
    const parsed = raw ? parseInt(raw, 10) : 0;
    return Number.isFinite(parsed) && parsed >= 0 ? parsed : 0;
  } catch {
    return 0;
  }
}

export function saveBestScore(score: number): void {
  try {
    localStorage.setItem(KEY_BEST, String(score));
  } catch {
    // ignore storage quota errors
  }
}

export function loadSoundEnabled(): boolean {
  try {
    const raw = localStorage.getItem(KEY_SOUND);
    if (raw === null) return true;
    return raw === 'true';
  } catch {
    return true;
  }
}

export function saveSoundEnabled(enabled: boolean): void {
  try {
    localStorage.setItem(KEY_SOUND, enabled ? 'true' : 'false');
  } catch {
    // ignore storage quota errors
  }
}

export function loadGridConfig(): GridConfig {
  try {
    const raw = localStorage.getItem(KEY_GRID_CONFIG);
    if (!raw) return { rows: DEFAULT_ROWS, cols: DEFAULT_COLS };
    const parsed = JSON.parse(raw) as Partial<GridConfig>;
    return {
      rows: clampGridDim(parsed.rows ?? DEFAULT_ROWS),
      cols: clampGridDim(parsed.cols ?? DEFAULT_COLS),
    };
  } catch {
    return { rows: DEFAULT_ROWS, cols: DEFAULT_COLS };
  }
}

export function saveGridConfig(config: GridConfig): void {
  try {
    localStorage.setItem(KEY_GRID_CONFIG, JSON.stringify(config));
  } catch {
    // ignore storage quota errors
  }
}

export function loadSavedState(): SavedState | null {
  try {
    const raw = localStorage.getItem(KEY_STATE);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as SavedState;
    if (
      !parsed ||
      !Array.isArray(parsed.board) ||
      parsed.board.length < MIN_GRID_DIM ||
      parsed.board.length > MAX_GRID_DIM ||
      !Array.isArray(parsed.board[0]) ||
      parsed.board[0].length < MIN_GRID_DIM ||
      parsed.board[0].length > MAX_GRID_DIM ||
      !Array.isArray(parsed.tray) ||
      parsed.tray.length !== 3
    ) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function saveGameState(
  board: (BlockColor | null)[][],
  tray: (BlockPiece | null)[],
  score: number,
  combo: number,
  movesWithoutClear: number
): void {
  try {
    const state: SavedState = {
      board: board.map((row) => row.map((cell) => (cell === null ? null : cell))),
      tray,
      score,
      combo,
      movesWithoutClear,
      rows: board.length,
      cols: board[0]?.length ?? DEFAULT_COLS,
    };
    localStorage.setItem(KEY_STATE, JSON.stringify(state));
  } catch {
    // ignore storage quota errors
  }
}
