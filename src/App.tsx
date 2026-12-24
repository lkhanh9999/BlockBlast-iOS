import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Lightbulb, RotateCcw, SlidersHorizontal, Volume2, VolumeX, X } from 'lucide-react';
import { StarfieldBackground } from './components/StarfieldBackground';
import { TileGlyph } from './components/TileGlyph';
import {
  canPlace,
  checkGameOver,
  clampGridDim,
  createEmptyBoard,
  evaluateNearGameOver,
  findBestHint,
  loadBestScore,
  loadGridConfig,
  loadSavedState,
  loadSoundEnabled,
  miniScaleForPiece,
  miniSizeForPiece,
  potentialClears,
  saveBestScore,
  saveGameState,
  saveGridConfig,
  saveSoundEnabled,
  spawnTray,
} from './game/logic';
import { soundEngine } from './game/soundEngine';
import { StageCanvasEngine } from './game/stageCanvas';
import {
  BlockColor,
  BlockPiece,
  BOARD_GAP,
  BoardCellRenderState,
  COLOR_PALETTE,
  GridConfig,
  GridPos,
  HintMove,
  MAX_GRID_DIM,
  MIN_GRID_DIM,
  TOUCH_FINGER_OFFSET_Y,
} from './game/types';

function buildRenderCells(
  board: (BlockColor | null)[][],
  ghostMap: Map<string, BlockColor>,
  highlightSet: Set<string>,
  hintMap: Map<string, BlockColor>
): BoardCellRenderState[][] {
  return board.map((row, r) =>
    row.map((col, c) => {
      const key = `${r},${c}`;
      const highlighted = highlightSet.has(key);
      if (col !== null) {
        return { kind: 'filled', color: col, highlighted };
      }
      const ghost = ghostMap.get(key);
      if (ghost !== undefined) {
        return { kind: 'ghost', color: ghost, highlighted, isHint: false };
      }
      const hintColor = hintMap.get(key);
      if (hintColor !== undefined) {
        return { kind: 'ghost', color: hintColor, highlighted, isHint: true };
      }
      return { kind: 'empty' };
    })
  );
}

const GRID_PRESETS: { label: string; rows: number; cols: number }[] = [
  { label: '6×6', rows: 6, cols: 6 },
  { label: '8×8', rows: 8, cols: 8 },
  { label: '10×10', rows: 10, cols: 10 },
  { label: '10×7', rows: 10, cols: 7 },
];

export default function App() {
  const boardGridRef = useRef<HTMLDivElement | null>(null);
  const slotRefs = useRef<(HTMLDivElement | null)[]>([null, null, null]);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const stageRef = useRef<StageCanvasEngine | null>(null);
  if (!stageRef.current) {
    stageRef.current = new StageCanvasEngine();
  }

  const initialConfig = loadGridConfig();
  const gridConfigRef = useRef<GridConfig>(initialConfig);
  const boardRef = useRef<(BlockColor | null)[][]>(
    createEmptyBoard(initialConfig.rows, initialConfig.cols)
  );
  const trayRef = useRef<(BlockPiece | null)[]>([null, null, null]);
  const scoreRef = useRef<number>(0);
  const bestScoreRef = useRef<number>(loadBestScore());
  const comboRef = useRef<number>(0);
  const movesWithoutClearRef = useRef<number>(0);
  const hasCelebratedBestRef = useRef<boolean>(false);
  const soundOnRef = useRef<boolean>(loadSoundEnabled());
  const activePointerIdRef = useRef<number | null>(null);
  const activeLiftOffsetRef = useRef<number>(0);
  const snapPosRef = useRef<GridPos | null>(null);
  const lastDragCenterRef = useRef<{ x: number; y: number }>({ x: 0, y: 0 });
  const ghostMapRef = useRef<Map<string, BlockColor>>(new Map());
  const highlightSetRef = useRef<Set<string>>(new Set());
  const hintMoveRef = useRef<HintMove | null>(null);
  const bannerTimerRef = useRef<number | null>(null);
  const gameOverTimerRef = useRef<number | null>(null);
  const initializedRef = useRef<boolean>(false);

  const [gridConfig, setGridConfig] = useState<GridConfig>(initialConfig);
  const [settingsOpen, setSettingsOpen] = useState<boolean>(false);
  const [draftRows, setDraftRows] = useState<number>(initialConfig.rows);
  const [draftCols, setDraftCols] = useState<number>(initialConfig.cols);

  const [bestScore, setBestScore] = useState<number>(() => bestScoreRef.current);
  const [soundOn, setSoundOn] = useState<boolean>(() => soundOnRef.current);
  const [score, setScore] = useState<number>(0);
  const [combo, setCombo] = useState<number>(0);
  const [cells, setCells] = useState<BoardCellRenderState[][]>(() =>
    buildRenderCells(boardRef.current, new Map(), new Set(), new Map())
  );
  const [tray, setTray] = useState<(BlockPiece | null)[]>([null, null, null]);
  const [hiddenTraySlot, setHiddenTraySlot] = useState<number | null>(null);
  const [trayGeneration, setTrayGeneration] = useState<number>(0);
  const [shakeKey, setShakeKey] = useState<number>(0);
  const [floatBanner, setFloatBanner] = useState<string | null>(null);
  const [isGameOver, setIsGameOver] = useState<boolean>(false);
  const [finalScore, setFinalScore] = useState<number>(0);
  const [finalBest, setFinalBest] = useState<number>(0);
  const [isNearGameOver, setIsNearGameOver] = useState<boolean>(false);
  const [activeHintSlot, setActiveHintSlot] = useState<number | null>(null);

  const buildHintMap = useCallback((): Map<string, BlockColor> => {
    const hint = hintMoveRef.current;
    const map = new Map<string, BlockColor>();
    if (!hint) return map;
    const piece = trayRef.current[hint.slot];
    if (!piece) return map;
    for (let r = 0; r < piece.shape.length; r++) {
      for (let c = 0; c < (piece.shape[r]?.length ?? 0); c++) {
        if (piece.shape[r][c] === 1) {
          map.set(`${hint.row + r},${hint.col + c}`, piece.color);
        }
      }
    }
    return map;
  }, []);

  const syncCells = useCallback(() => {
    const hintMap = ghostMapRef.current.size > 0 ? new Map<string, BlockColor>() : buildHintMap();
    setCells(
      buildRenderCells(boardRef.current, ghostMapRef.current, highlightSetRef.current, hintMap)
    );
  }, [buildHintMap]);

  const clearHint = useCallback(() => {
    if (hintMoveRef.current !== null) {
      hintMoveRef.current = null;
      setActiveHintSlot(null);
    }
  }, []);

  const refreshDangerState = useCallback(() => {
    const danger = evaluateNearGameOver(boardRef.current, trayRef.current);
    setIsNearGameOver(danger);
  }, []);

  const showBanner = useCallback((text: string) => {
    if (bannerTimerRef.current !== null) {
      window.clearTimeout(bannerTimerRef.current);
    }
    setFloatBanner(text);
    bannerTimerRef.current = window.setTimeout(() => {
      setFloatBanner((curr) => (curr === text ? null : curr));
    }, 950);
  }, []);

  const triggerBoardShake = useCallback(() => {
    setShakeKey((k) => k + 1);
  }, []);

  const getBoardRect = useCallback((): DOMRect | null => {
    return boardGridRef.current?.getBoundingClientRect() ?? null;
  }, []);

  const getCellSize = useCallback((): number => {
    const rect = getBoardRect();
    if (!rect || rect.width <= 0) return 38;
    return (rect.width + BOARD_GAP) / gridConfigRef.current.cols - BOARD_GAP;
  }, [getBoardRect]);

  const startNewGame = useCallback(
    (userInitiated = false, overrideConfig?: GridConfig) => {
      if (gameOverTimerRef.current !== null) {
        window.clearTimeout(gameOverTimerRef.current);
        gameOverTimerRef.current = null;
      }
      if (bannerTimerRef.current !== null) {
        window.clearTimeout(bannerTimerRef.current);
        bannerTimerRef.current = null;
      }

      const nextConfig = overrideConfig ?? gridConfigRef.current;
      gridConfigRef.current = nextConfig;
      setGridConfig(nextConfig);
      saveGridConfig(nextConfig);

      const empty = createEmptyBoard(nextConfig.rows, nextConfig.cols);
      boardRef.current = empty;
      ghostMapRef.current = new Map();
      highlightSetRef.current = new Set();
      hintMoveRef.current = null;
      setActiveHintSlot(null);
      snapPosRef.current = null;
      activePointerIdRef.current = null;

      scoreRef.current = 0;
      comboRef.current = 0;
      movesWithoutClearRef.current = 0;
      hasCelebratedBestRef.current = false;

      const freshTray = spawnTray(empty);
      trayRef.current = freshTray;

      setScore(0);
      setCombo(0);
      setIsGameOver(false);
      setIsNearGameOver(false);
      setFloatBanner(null);
      setHiddenTraySlot(null);
      setTray(freshTray);
      setTrayGeneration((g) => g + 1);
      syncCells();

      stageRef.current?.clearDragImmediately();
      stageRef.current?.clearAllEffects();

      saveGameState(empty, freshTray, 0, 0, 0);

      if (userInitiated && soundOnRef.current) {
        soundEngine.unlock();
        soundEngine.buttonTap();
        window.setTimeout(() => {
          if (soundOnRef.current) soundEngine.traySpawn();
        }, 80);
      }
    },
    [syncCells]
  );

  useEffect(() => {
    if (initializedRef.current) return;
    initializedRef.current = true;

    const saved = loadSavedState();
    if (saved) {
      const rows = saved.board.length;
      const cols = saved.board[0]?.length ?? 8;
      const restoredConfig: GridConfig = { rows, cols };
      gridConfigRef.current = restoredConfig;
      setGridConfig(restoredConfig);
      setDraftRows(rows);
      setDraftCols(cols);

      const restoredBoard: (BlockColor | null)[][] = saved.board.map((row) =>
        row.map((val) => (val === null ? null : (val as BlockColor)))
      );
      boardRef.current = restoredBoard;
      trayRef.current = saved.tray;
      scoreRef.current = saved.score;
      comboRef.current = saved.combo;
      movesWithoutClearRef.current = saved.movesWithoutClear;

      setScore(saved.score);
      setCombo(saved.combo);
      setTray(saved.tray);
      setTrayGeneration((g) => g + 1);
      syncCells();
      refreshDangerState();

      if (checkGameOver(restoredBoard, saved.tray)) {
        setFinalScore(saved.score);
        setFinalBest(bestScoreRef.current);
        setIsGameOver(true);
      }
    } else {
      startNewGame(false);
    }
  }, [refreshDangerState, startNewGame, syncCells]);

  useEffect(() => {
    const engine = stageRef.current;
    engine?.attach(canvasRef.current);
    const onResize = () => engine?.resize();
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
      engine?.attach(null);
      if (bannerTimerRef.current !== null) window.clearTimeout(bannerTimerRef.current);
      if (gameOverTimerRef.current !== null) window.clearTimeout(gameOverTimerRef.current);
    };
  }, []);

  const toggleSound = useCallback(() => {
    soundEngine.unlock();
    const next = !soundOnRef.current;
    soundOnRef.current = next;
    setSoundOn(next);
    saveSoundEnabled(next);
    if (next) soundEngine.buttonTap();
  }, []);

  const handleRequestHint = useCallback(() => {
    if (isGameOver) return;
    soundEngine.unlock();
    if (soundOnRef.current) soundEngine.buttonTap();

    const best = findBestHint(boardRef.current, trayRef.current);
    if (!best) {
      showBanner('Không còn nước đi!');
      return;
    }

    hintMoveRef.current = best;
    setActiveHintSlot(best.slot);

    const piece = trayRef.current[best.slot];
    if (piece) {
      const clears = potentialClears(boardRef.current, piece.shape, best.row, best.col);
      const highlights = new Set<string>();
      const boardRows = boardRef.current.length;
      const boardCols = boardRef.current[0]?.length ?? 0;
      for (const r of clears.rows) {
        for (let c = 0; c < boardCols; c++) highlights.add(`${r},${c}`);
      }
      for (const c of clears.cols) {
        for (let r = 0; r < boardRows; r++) highlights.add(`${r},${c}`);
      }
      highlightSetRef.current = highlights;
    }

    syncCells();
    if (best.clearsLines > 0) {
      showBanner(`GỢI Ý: XOÁ ${best.clearsLines} HÀNG! 💡`);
    } else {
      showBanner('VỊ TRÍ TỐT NHẤT! 💡');
    }
  }, [isGameOver, showBanner, syncCells]);

  const openSettings = useCallback(() => {
    soundEngine.unlock();
    if (soundOnRef.current) soundEngine.buttonTap();
    setDraftRows(gridConfigRef.current.rows);
    setDraftCols(gridConfigRef.current.cols);
    setSettingsOpen(true);
  }, []);

  const applyCustomGrid = useCallback(() => {
    const next: GridConfig = {
      rows: clampGridDim(draftRows),
      cols: clampGridDim(draftCols),
    };
    setSettingsOpen(false);
    startNewGame(true, next);
    showBanner(`LƯỚI ${next.cols}×${next.rows}!`);
  }, [draftCols, draftRows, showBanner, startNewGame]);

  const placePiece = useCallback(
    (slot: number, piece: BlockPiece, startR: number, startC: number) => {
      const board = boardRef.current;
      const boardRows = board.length;
      const boardCols = board[0]?.length ?? 0;
      const rows = piece.shape.length;
      const cols = piece.shape[0]?.length ?? 0;

      let placedCount = 0;
      for (let r = 0; r < rows; r++) {
        for (let c = 0; c < cols; c++) {
          if (piece.shape[r][c] === 1) {
            board[startR + r][startC + c] = piece.color;
            placedCount++;
          }
        }
      }

      clearHint();
      highlightSetRef.current = new Set();

      const nextTray = [...trayRef.current];
      nextTray[slot] = null;
      trayRef.current = nextTray;
      setTray(nextTray);

      scoreRef.current += placedCount;

      const fullRows: number[] = [];
      for (let r = 0; r < boardRows; r++) {
        if (board[r].every((cell) => cell !== null)) fullRows.push(r);
      }
      const fullCols: number[] = [];
      for (let c = 0; c < boardCols; c++) {
        let all = true;
        for (let r = 0; r < boardRows; r++) {
          if (board[r][c] === null) {
            all = false;
            break;
          }
        }
        if (all) fullCols.push(c);
      }
      const totalLines = fullRows.length + fullCols.length;
      const boardRect = getBoardRect();

      if (totalLines > 0) {
        comboRef.current += 1;
        movesWithoutClearRef.current = 0;
        const bonus =
          totalLines * 10 * comboRef.current + (totalLines >= 2 ? totalLines * 5 : 0);
        scoreRef.current += bonus;

        const toClearKeys = new Set<string>();
        for (const r of fullRows) {
          for (let c = 0; c < boardCols; c++) toClearKeys.add(`${r},${c}`);
        }
        for (const c of fullCols) {
          for (let r = 0; r < boardRows; r++) toClearKeys.add(`${r},${c}`);
        }

        const engine = stageRef.current;
        if (boardRect && engine) {
          const stepX = (boardRect.width + BOARD_GAP) / boardCols;
          const stepY = (boardRect.height + BOARD_GAP) / boardRows;
          const cellW = stepX - BOARD_GAP;
          const cellH = stepY - BOARD_GAP;
          const flashColor = COLOR_PALETTE[piece.color].flat;

          for (const r of fullRows) {
            engine.spawnLineFlash(true, r, boardRect, boardRows, boardCols, flashColor);
          }
          for (const c of fullCols) {
            engine.spawnLineFlash(false, c, boardRect, boardRows, boardCols, flashColor);
          }

          let sumX = 0;
          let sumY = 0;
          let clearCount = 0;
          toClearKeys.forEach((key) => {
            const [rStr, cStr] = key.split(',');
            const r = parseInt(rStr, 10);
            const c = parseInt(cStr, 10);
            const cx = boardRect.left + c * stepX + cellW / 2;
            const cy = boardRect.top + r * stepY + cellH / 2;
            sumX += cx;
            sumY += cy;
            clearCount++;
            const col = board[r][c];
            if (col !== null) {
              const burstHex = COLOR_PALETTE[col].flat;
              engine.spawnClearingTile(cx, cy, col, Math.min(cellW, cellH));
              engine.spawnBurst(cx, cy, burstHex, totalLines >= 2 ? 8 : 6);
            }
            board[r][c] = null;
          });

          if (clearCount > 0) {
            const popupColor = comboRef.current >= 2 ? '#4EF2FF' : '#FFE047';
            engine.spawnFloatingPopup(
              `+${placedCount + bonus}`,
              sumX / clearCount,
              sumY / clearCount,
              popupColor
            );
          }
        } else {
          toClearKeys.forEach((key) => {
            const [rStr, cStr] = key.split(',');
            board[parseInt(rStr, 10)][parseInt(cStr, 10)] = null;
          });
        }

        if (soundOnRef.current) {
          soundEngine.clear(comboRef.current + totalLines - 1);
        }
        if (totalLines >= 2 || comboRef.current >= 2) {
          triggerBoardShake();
        }
        if (comboRef.current >= 2) {
          showBanner(`COMBO x${comboRef.current}! +${bonus}`);
        } else if (totalLines >= 2) {
          showBanner(totalLines >= 3 ? 'TUYỆT ĐỈNH! ✨' : 'XUẤT SẮC! ✨');
        }
      } else {
        if (soundOnRef.current) soundEngine.place();
        movesWithoutClearRef.current += 1;
        if (movesWithoutClearRef.current >= 3) {
          comboRef.current = 0;
        }
      }

      setScore(scoreRef.current);
      setCombo(comboRef.current);
      syncCells();

      const previousBest = bestScoreRef.current;
      if (scoreRef.current > bestScoreRef.current) {
        bestScoreRef.current = scoreRef.current;
        setBestScore(scoreRef.current);
        saveBestScore(scoreRef.current);
        if (previousBest > 0 && !hasCelebratedBestRef.current) {
          hasCelebratedBestRef.current = true;
          if (boardRect) {
            stageRef.current?.spawnCelebrationSparkles(boardRect);
          }
          if (soundOnRef.current) {
            window.setTimeout(() => {
              if (soundOnRef.current) soundEngine.newRecord();
            }, 180);
          }
          showBanner('KỶ LỤC MỚI! 👑');
        }
      }

      let currentTray = trayRef.current;
      if (currentTray.every((p) => p === null)) {
        const spawned = spawnTray(board);
        currentTray = spawned;
        trayRef.current = spawned;
        setTray(spawned);
        setTrayGeneration((g) => g + 1);
        if (soundOnRef.current) {
          window.setTimeout(() => {
            if (soundOnRef.current) soundEngine.traySpawn();
          }, 140);
        }
      }

      saveGameState(
        board,
        currentTray,
        scoreRef.current,
        comboRef.current,
        movesWithoutClearRef.current
      );

      refreshDangerState();

      if (checkGameOver(board, currentTray)) {
        const snapFinalScore = scoreRef.current;
        const snapFinalBest = bestScoreRef.current;
        setIsNearGameOver(false);
        gameOverTimerRef.current = window.setTimeout(() => {
          if (soundOnRef.current) soundEngine.gameOver();
          setFinalScore(snapFinalScore);
          setFinalBest(snapFinalBest);
          setIsGameOver(true);
        }, 350);
      }
    },
    [clearHint, getBoardRect, refreshDangerState, showBanner, syncCells, triggerBoardShake]
  );

  const handleDragMove = useCallback(
    (clientX: number, clientY: number) => {
      const engine = stageRef.current;
      const slot = engine?.activeSlot;
      if (!engine || slot === null || slot === undefined) return;
      const piece = trayRef.current[slot];
      const boardRect = getBoardRect();
      if (!piece || !boardRect || boardRect.width <= 0) return;

      engine.updateFinger(clientX, clientY);

      const boardRows = gridConfigRef.current.rows;
      const boardCols = gridConfigRef.current.cols;
      const stepX = (boardRect.width + BOARD_GAP) / boardCols;
      const stepY = (boardRect.height + BOARD_GAP) / boardRows;
      const rows = piece.shape.length;
      const cols = piece.shape[0]?.length ?? 0;
      const pieceW = cols * stepX - BOARD_GAP;
      const pieceH = rows * stepY - BOARD_GAP;
      const centerX = clientX;
      const centerY = clientY - activeLiftOffsetRef.current;
      lastDragCenterRef.current = { x: centerX, y: centerY };

      const left = centerX - pieceW / 2;
      const top = centerY - pieceH / 2;
      const col = Math.round((left - boardRect.left) / stepX);
      const row = Math.round((top - boardRect.top) / stepY);

      const prev = snapPosRef.current;
      if (prev && prev.r === row && prev.c === col) return;
      snapPosRef.current = { r: row, c: col };

      if (canPlace(boardRef.current, piece.shape, row, col)) {
        const ghosts = new Map<string, BlockColor>();
        for (let r = 0; r < rows; r++) {
          for (let c = 0; c < cols; c++) {
            if (piece.shape[r][c] === 1) {
              ghosts.set(`${row + r},${col + c}`, piece.color);
            }
          }
        }
        ghostMapRef.current = ghosts;

        const clears = potentialClears(boardRef.current, piece.shape, row, col);
        const highlights = new Set<string>();
        for (const r of clears.rows) {
          for (let c = 0; c < boardCols; c++) highlights.add(`${r},${c}`);
        }
        for (const c of clears.cols) {
          for (let r = 0; r < boardRows; r++) highlights.add(`${r},${c}`);
        }
        highlightSetRef.current = highlights;
        syncCells();
      } else if (ghostMapRef.current.size > 0 || highlightSetRef.current.size > 0) {
        ghostMapRef.current = new Map();
        highlightSetRef.current = new Set();
        syncCells();
      }
    },
    [getBoardRect, syncCells]
  );

  const handleDragEnd = useCallback(() => {
    const engine = stageRef.current;
    const slot = engine?.activeSlot;
    activePointerIdRef.current = null;

    if (!engine || slot === null || slot === undefined) {
      engine?.clearDragImmediately();
      setHiddenTraySlot(null);
      snapPosRef.current = null;
      if (ghostMapRef.current.size > 0 || highlightSetRef.current.size > 0) {
        ghostMapRef.current = new Map();
        highlightSetRef.current = new Set();
        syncCells();
      }
      return;
    }

    const piece = trayRef.current[slot];
    if (!piece) {
      engine.clearDragImmediately();
      setHiddenTraySlot(null);
      snapPosRef.current = null;
      return;
    }

    const currentSnap = snapPosRef.current;
    const boardRect = getBoardRect();
    const center = lastDragCenterRef.current;
    const wasOnBoard =
      boardRect !== null &&
      center.x >= boardRect.left - 16 &&
      center.x <= boardRect.right + 16 &&
      center.y >= boardRect.top - 16 &&
      center.y <= boardRect.bottom + 16;

    snapPosRef.current = null;
    ghostMapRef.current = new Map();
    highlightSetRef.current = new Set();

    if (currentSnap && canPlace(boardRef.current, piece.shape, currentSnap.r, currentSnap.c)) {
      engine.clearDragImmediately();
      setHiddenTraySlot(null);
      placePiece(slot, piece, currentSnap.r, currentSnap.c);
    } else {
      syncCells();
      if (wasOnBoard && soundOnRef.current) {
        soundEngine.invalidDrop();
      }
      const slotEl = slotRefs.current[slot];
      if (slotEl) {
        const rect = slotEl.getBoundingClientRect();
        const targetX = rect.left + rect.width / 2;
        const targetY = rect.top + rect.height / 2;
        engine.snapBack(
          targetX,
          targetY,
          miniScaleForPiece(piece, getCellSize()),
          () => {
            setHiddenTraySlot((curr) => (curr === slot ? null : curr));
          }
        );
      } else {
        engine.clearDragImmediately();
        setHiddenTraySlot(null);
      }
    }
  }, [getBoardRect, getCellSize, placePiece, syncCells]);

  useEffect(() => {
    const onMove = (e: PointerEvent) => {
      if (activePointerIdRef.current !== e.pointerId) return;
      handleDragMove(e.clientX, e.clientY);
    };
    const onUp = (e: PointerEvent) => {
      if (activePointerIdRef.current !== e.pointerId) return;
      handleDragEnd();
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onUp);
    };
  }, [handleDragEnd, handleDragMove]);

  const handleSlotPointerDown = useCallback(
    (slot: number, e: React.PointerEvent<HTMLDivElement>) => {
      if (isGameOver || settingsOpen) return;
      const piece = trayRef.current[slot];
      const engine = stageRef.current;
      if (!piece || !engine || activePointerIdRef.current !== null) return;

      e.preventDefault();
      soundEngine.unlock();

      activePointerIdRef.current = e.pointerId;
      const liftY = e.pointerType === 'touch' ? TOUCH_FINGER_OFFSET_Y : 0;
      activeLiftOffsetRef.current = liftY;
      snapPosRef.current = null;

      const cellSize = getCellSize();
      const miniScale = miniScaleForPiece(piece, cellSize);

      setHiddenTraySlot(slot);
      engine.beginDrag(slot, piece, e.clientX, e.clientY, cellSize, miniScale, liftY);
      if (soundOnRef.current) soundEngine.pickup();

      handleDragMove(e.clientX, e.clientY);
    },
    [getCellSize, handleDragMove, isGameOver, settingsOpen]
  );

  // Compute responsive square-cell board dimensions for any rows x cols
  const aspectRatio = gridConfig.cols / gridConfig.rows;

  return (
    <div className="relative w-full h-full flex items-center justify-center overflow-hidden select-none">
      <StarfieldBackground />

      <div className="relative z-10 w-full max-w-[440px] h-full flex flex-col justify-between px-4 py-3 gap-2.5">
        {/* Header */}
        <header className="flex items-center justify-between pt-1 shrink-0 gap-2">
          <div className="flex items-center gap-1.5 px-3 py-2 rounded-full bg-white/[0.11] border border-[#FFD54F]/[0.28]">
            <span className="text-base leading-none">👑</span>
            <span className="text-[16px] font-bold text-[#FFD54F] tabular-nums leading-none">
              {bestScore}
            </span>
          </div>

          <div className="flex items-center gap-2">
            {/* Smart Hint Button — glows amber when near game over */}
            <button
              type="button"
              onClick={handleRequestHint}
              aria-label="Gợi ý nước đi"
              title="Gợi ý nước đi"
              className={`relative w-10 h-10 rounded-[12px] active:scale-95 transition flex items-center justify-center cursor-pointer ${
                isNearGameOver
                  ? 'bg-gradient-to-b from-[#FFE047] to-[#FFA033] text-[#122249] bb-btn-alert'
                  : 'bg-white/[0.12] hover:bg-white/[0.18] text-[#FFE047]'
              }`}
            >
              <Lightbulb className="w-[18px] h-[18px]" strokeWidth={2.5} />
              {isNearGameOver && (
                <span className="absolute -top-1 -right-1 w-2.5 h-2.5 rounded-full bg-[#FF5E6C] ring-2 ring-[#0A1328]" />
              )}
            </button>

            {/* Custom Grid Size Button */}
            <button
              type="button"
              onClick={openSettings}
              aria-label="Tùy chỉnh kích thước lưới"
              title="Tùy chỉnh lưới"
              className="w-10 h-10 rounded-[12px] bg-white/[0.12] hover:bg-white/[0.18] active:scale-95 transition flex items-center justify-center text-white cursor-pointer"
            >
              <SlidersHorizontal className="w-[18px] h-[18px]" />
            </button>

            <button
              type="button"
              onClick={toggleSound}
              aria-label={soundOn ? 'Mute sound' : 'Unmute sound'}
              className="w-10 h-10 rounded-[12px] bg-white/[0.12] hover:bg-white/[0.18] active:scale-95 transition flex items-center justify-center text-white cursor-pointer"
            >
              {soundOn ? (
                <Volume2 className="w-[18px] h-[18px]" />
              ) : (
                <VolumeX className="w-[18px] h-[18px]" />
              )}
            </button>

            <button
              type="button"
              onClick={() => startNewGame(true)}
              aria-label="Restart game"
              className="w-10 h-10 rounded-[12px] bg-white/[0.12] hover:bg-white/[0.18] active:scale-95 transition flex items-center justify-center text-white cursor-pointer"
            >
              <RotateCcw className="w-[18px] h-[18px]" />
            </button>
          </div>
        </header>

        {/* Score, Grid Size Tag & Combo */}
        <div className="flex flex-col items-center justify-center gap-1 shrink-0">
          <div
            className="text-[46px] font-black leading-none tabular-nums"
            style={{
              backgroundImage: 'linear-gradient(180deg, #FFFFFF 0%, #CFE8FF 100%)',
              WebkitBackgroundClip: 'text',
              WebkitTextFillColor: 'transparent',
              filter:
                'drop-shadow(0 2px 10px rgba(78, 242, 255, 0.28)) drop-shadow(0 3px 6px rgba(0, 0, 0, 0.35))',
            }}
          >
            {score}
          </div>
          <div className="flex items-center gap-2 min-h-[22px]">
            <span className="text-[11px] font-bold tracking-wider text-white/55 tabular-nums">
              {gridConfig.cols}×{gridConfig.rows}
            </span>
            {combo >= 2 && (
              <span
                className="text-[13px] font-extrabold tracking-wide text-[#4EF2FF] px-2.5 py-0.5 rounded-full bg-[#4EF2FF]/[0.16]"
                style={{ boxShadow: '0 0 12px rgba(78, 242, 255, 0.45)' }}
              >
                🔥 COMBO x{combo}
              </span>
            )}
            {isNearGameOver && !isGameOver && (
              <button
                type="button"
                onClick={handleRequestHint}
                className="text-[12px] font-extrabold text-[#FFE047] px-2.5 py-0.5 rounded-full bg-[#FFE047]/[0.16] border border-[#FFE047]/40 cursor-pointer"
              >
                Sắp thua! Gợi ý
              </button>
            )}
          </div>
        </div>

        {/* Dynamic Rectangular Board */}
        <div className="w-full flex-1 flex items-center justify-center min-h-0">
          <div
            key={shakeKey}
            className={`p-[10px] rounded-[18px] bg-[#0B1326] relative ${
              shakeKey > 0 ? 'bb-shake-active' : ''
            }`}
            style={{
              aspectRatio: `${aspectRatio}`,
              width: `min(100%, calc((100dvh - 275px) * ${aspectRatio}))`,
              maxHeight: '100%',
              boxShadow: isNearGameOver
                ? '0 8px 32px rgba(0, 0, 0, 0.5), 0 0 28px rgba(255, 94, 108, 0.28), inset 0 0 0 2px rgba(255, 224, 71, 0.38)'
                : '0 8px 32px rgba(0, 0, 0, 0.5), 0 0 28px rgba(50, 215, 255, 0.14), inset 0 0 0 2px rgba(78, 242, 255, 0.22)',
            }}
          >
            <div
              ref={boardGridRef}
              className="w-full h-full grid"
              style={{
                gridTemplateColumns: `repeat(${gridConfig.cols}, minmax(0, 1fr))`,
                gridTemplateRows: `repeat(${gridConfig.rows}, minmax(0, 1fr))`,
                gap: `${BOARD_GAP}px`,
              }}
            >
              {cells.map((row, r) =>
                row.map((cell, c) => (
                  <div
                    key={`${r}-${c}`}
                    className="w-full h-full rounded-[6px] bg-[#172546] relative"
                  >
                    {cell.kind === 'filled' && (
                      <TileGlyph color={cell.color} isHighlighted={cell.highlighted} />
                    )}
                    {cell.kind === 'ghost' && (
                      <TileGlyph
                        color={cell.color}
                        isGhost
                        isHighlighted={cell.highlighted}
                        isHint={cell.isHint}
                      />
                    )}
                  </div>
                ))
              )}
            </div>
          </div>
        </div>

        {/* 3-Slot Tray */}
        <div className="grid grid-cols-3 gap-[10px] h-[112px] pb-2 shrink-0">
          {[0, 1, 2].map((slot) => {
            const piece = tray[slot];
            const isHidden = hiddenTraySlot === slot;
            const isHinted = activeHintSlot === slot && !isHidden;
            const miniSize = piece ? miniSizeForPiece(piece) : 16;

            return (
              <div
                key={slot}
                ref={(el) => {
                  slotRefs.current[slot] = el;
                }}
                onPointerDown={(e) => handleSlotPointerDown(slot, e)}
                className={`rounded-[14px] flex items-center justify-center touch-none cursor-grab active:cursor-grabbing transition ${
                  isHinted
                    ? 'bg-[#FFE047]/[0.14] border-2 border-[#FFE047] shadow-[0_0_18px_rgba(255,224,71,0.5)]'
                    : 'bg-white/[0.05] border border-white/[0.08]'
                }`}
              >
                {piece && !isHidden && (
                  <div
                    key={`${slot}-${trayGeneration}`}
                    className="bb-tray-pop flex flex-col gap-[2px] pointer-events-none"
                  >
                    {piece.shape.map((row, r) => (
                      <div key={r} className="flex gap-[2px]">
                        {row.map((val, c) => (
                          <div key={c} style={{ width: miniSize, height: miniSize }}>
                            {val === 1 ? <TileGlyph color={piece.color} mini /> : null}
                          </div>
                        ))}
                      </div>
                    ))}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </div>

      {/* 60-120fps Canvas Stage Overlay */}
      <canvas ref={canvasRef} className="fixed inset-0 z-20 pointer-events-none" />

      {/* Floating Banner */}
      {floatBanner && (
        <div className="fixed inset-0 z-30 flex items-center justify-center pointer-events-none px-6">
          <div
            key={floatBanner}
            className="bb-banner-pop text-[30px] font-black text-center leading-tight"
            style={{
              backgroundImage:
                'linear-gradient(180deg, #FFFFFF 0%, #FFE047 55%, #FFA033 100%)',
              WebkitBackgroundClip: 'text',
              WebkitTextFillColor: 'transparent',
              filter:
                'drop-shadow(0 0 14px rgba(255, 224, 71, 0.85)) drop-shadow(0 4px 6px rgba(0, 0, 0, 0.75))',
            }}
          >
            {floatBanner}
          </div>
        </div>
      )}

      {/* Custom Grid Settings Modal */}
      {settingsOpen && (
        <div className="fixed inset-0 z-40 bg-black/75 flex items-center justify-center p-6">
          <div
            className="w-full max-w-[330px] rounded-[24px] p-6 border-2 border-white/15 flex flex-col gap-5"
            style={{
              background: 'linear-gradient(180deg, #21376B 0%, #142246 100%)',
              boxShadow: '0 24px 48px rgba(0, 0, 0, 0.6)',
            }}
          >
            <div className="flex items-center justify-between">
              <h2 className="text-[20px] font-black text-white">TUỲ CHỈNH LƯỚI</h2>
              <button
                type="button"
                onClick={() => setSettingsOpen(false)}
                aria-label="Đóng"
                className="w-8 h-8 rounded-[10px] bg-white/10 hover:bg-white/20 flex items-center justify-center text-white cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="flex flex-col gap-4">
              <div className="flex flex-col gap-1.5">
                <div className="flex items-center justify-between text-[14px] font-bold">
                  <span className="text-white/80">Số ô ngang (Cột)</span>
                  <span className="text-[#4EF2FF] tabular-nums text-[17px]">{draftCols}</span>
                </div>
                <input
                  type="range"
                  min={MIN_GRID_DIM}
                  max={MAX_GRID_DIM}
                  value={draftCols}
                  onChange={(e) => setDraftCols(Number(e.target.value))}
                  className="w-full accent-[#4EF2FF] cursor-pointer"
                />
              </div>

              <div className="flex flex-col gap-1.5">
                <div className="flex items-center justify-between text-[14px] font-bold">
                  <span className="text-white/80">Số ô dọc (Hàng)</span>
                  <span className="text-[#FFE047] tabular-nums text-[17px]">{draftRows}</span>
                </div>
                <input
                  type="range"
                  min={MIN_GRID_DIM}
                  max={MAX_GRID_DIM}
                  value={draftRows}
                  onChange={(e) => setDraftRows(Number(e.target.value))}
                  className="w-full accent-[#FFE047] cursor-pointer"
                />
              </div>

              <div className="grid grid-cols-4 gap-2">
                {GRID_PRESETS.map((p) => {
                  const active = draftRows === p.rows && draftCols === p.cols;
                  return (
                    <button
                      key={p.label}
                      type="button"
                      onClick={() => {
                        setDraftRows(p.rows);
                        setDraftCols(p.cols);
                      }}
                      className={`py-2 rounded-[10px] text-[13px] font-extrabold cursor-pointer transition ${
                        active
                          ? 'bg-[#4EF2FF] text-[#0A1328]'
                          : 'bg-white/10 text-white/85 hover:bg-white/20'
                      }`}
                    >
                      {p.label}
                    </button>
                  );
                })}
              </div>
            </div>

            <button
              type="button"
              onClick={applyCustomGrid}
              className="w-full py-3.5 rounded-[16px] text-[17px] font-extrabold text-white cursor-pointer active:translate-y-[2px] transition"
              style={{
                background: 'linear-gradient(180deg, #4CD964 0%, #21A638 100%)',
                boxShadow: '0 5px 0 #157526',
              }}
            >
              ÁP DỤNG ({draftCols}×{draftRows})
            </button>
          </div>
        </div>
      )}

      {/* Game Over Overlay */}
      {isGameOver && (
        <div className="fixed inset-0 z-40 bg-black/75 flex items-center justify-center p-6">
          <div
            className="w-full max-w-[310px] rounded-[24px] p-6 border-2 border-white/15 flex flex-col items-center gap-4"
            style={{
              background: 'linear-gradient(180deg, #21376B 0%, #142246 100%)',
              boxShadow: '0 24px 48px rgba(0, 0, 0, 0.6)',
            }}
          >
            <h2 className="text-[30px] font-black text-[#FF6B78] leading-none">
              HẾT LƯỢT!
            </h2>
            <div className="flex flex-col items-center gap-1">
              <span className="text-[12px] font-bold text-white/70 tracking-wider">
                ĐIỂM CỦA BẠN
              </span>
              <span className="text-[46px] font-black text-white leading-none tabular-nums">
                {finalScore}
              </span>
            </div>
            <div className="text-[17px] font-bold text-[#FFD54F] tabular-nums">
              👑 Kỷ lục: {finalBest}
            </div>
            <button
              type="button"
              onClick={() => startNewGame(true)}
              className="w-full mt-1.5 py-3.5 rounded-[16px] text-[19px] font-extrabold text-white cursor-pointer active:translate-y-[2px] transition"
              style={{
                background: 'linear-gradient(180deg, #4CD964 0%, #21A638 100%)',
                boxShadow: '0 5px 0 #157526',
              }}
            >
              CHƠI LẠI
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
