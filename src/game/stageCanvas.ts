import {
  BlockColor,
  BlockPiece,
  BOARD_GAP,
  COLOR_PALETTE,
  ParticleKind,
} from './types';

type DragMode = 'idle' | 'dragging' | 'snappingBack';

interface ClearingTileAnim {
  color: BlockColor;
  x: number;
  y: number;
  cellSize: number;
  elapsed: number;
  duration: number;
}

interface LineFlashAnim {
  isRow: boolean;
  index: number;
  boardRect: DOMRect;
  gridRows: number;
  gridCols: number;
  color: string;
  cellSize: number;
  alpha: number;
  thicknessScale: number;
}

interface ParticleAnim {
  kind: ParticleKind;
  color: string;
  x: number;
  y: number;
  vx: number;
  vy: number;
  size: number;
  alpha: number;
  rotation: number;
  vr: number;
}

interface PopupAnim {
  text: string;
  color: string;
  x: number;
  y: number;
  alpha: number;
  scale: number;
}

interface SpringState {
  value: number;
  velocity: number;
}

function stepSpring(
  state: SpringState,
  target: number,
  stiffness: number,
  damping: number,
  dt: number
): void {
  const subSteps = 2;
  const subDt = dt / subSteps;
  for (let i = 0; i < subSteps; i++) {
    const force = (target - state.value) * stiffness;
    const accel = force - state.velocity * damping;
    state.velocity += accel * subDt;
    state.value += state.velocity * subDt;
  }
}

function drawRoundedRectPath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
): void {
  const radius = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.arcTo(x + w, y, x + w, y + h, radius);
  ctx.arcTo(x + w, y + h, x, y + h, radius);
  ctx.arcTo(x, y + h, x, y, radius);
  ctx.arcTo(x, y, x + w, y, radius);
  ctx.closePath();
}

function drawTile(
  ctx: CanvasRenderingContext2D,
  color: BlockColor,
  x: number,
  y: number,
  size: number,
  cornerRadius: number,
  isHighlighted: boolean
): void {
  const spec = COLOR_PALETTE[color];
  ctx.save();

  if (isHighlighted) {
    ctx.save();
    ctx.shadowColor = 'rgba(78, 242, 255, 0.85)';
    ctx.shadowBlur = 10;
    drawRoundedRectPath(ctx, x, y, size, size, cornerRadius);
    ctx.fillStyle = spec.flat;
    ctx.fill();
    ctx.restore();
  }

  ctx.save();
  drawRoundedRectPath(ctx, x, y, size, size, cornerRadius);
  ctx.clip();

  const grad = ctx.createLinearGradient(x, y, x + size, y + size);
  grad.addColorStop(0, spec.top);
  grad.addColorStop(1, spec.bottom);
  ctx.fillStyle = grad;
  ctx.fillRect(x, y, size, size);

  const sheenPad = 2;
  const sheenSize = Math.max(2, size - sheenPad * 2);
  drawRoundedRectPath(
    ctx,
    x + sheenPad,
    y + sheenPad,
    sheenSize,
    sheenSize,
    Math.max(2, cornerRadius - 2)
  );
  ctx.clip();

  const topAlpha = isHighlighted ? 0.62 : 0.42;
  const sheenGrad = ctx.createLinearGradient(0, y + sheenPad, 0, y + sheenPad + sheenSize);
  sheenGrad.addColorStop(0, `rgba(255,255,255,${topAlpha})`);
  sheenGrad.addColorStop(0.44, 'rgba(255,255,255,0)');
  ctx.fillStyle = sheenGrad;
  ctx.fillRect(x + sheenPad, y + sheenPad, sheenSize, sheenSize);
  ctx.restore();

  const strokeWidth = isHighlighted ? 2.4 : 1.5;
  const half = strokeWidth / 2;
  drawRoundedRectPath(
    ctx,
    x + half,
    y + half,
    size - strokeWidth,
    size - strokeWidth,
    Math.max(1, cornerRadius - half)
  );
  const borderGrad = ctx.createLinearGradient(x, y, x + size, y + size);
  borderGrad.addColorStop(0, `rgba(255,255,255,${isHighlighted ? 0.95 : 0.55})`);
  borderGrad.addColorStop(1, 'rgba(0,0,0,0.32)');
  ctx.strokeStyle = borderGrad;
  ctx.lineWidth = strokeWidth;
  ctx.stroke();

  if (isHighlighted) {
    drawRoundedRectPath(ctx, x + 0.75, y + 0.75, size - 1.5, size - 1.5, cornerRadius);
    ctx.strokeStyle = 'rgba(78, 242, 255, 0.85)';
    ctx.lineWidth = 1.5;
    ctx.stroke();
  }

  ctx.restore();
}

function drawSparklePath(ctx: CanvasRenderingContext2D, r: number): void {
  const inner = r * 0.28;
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const angle = (i * Math.PI) / 4;
    const dist = i % 2 === 0 ? r : inner;
    const px = Math.cos(angle) * dist;
    const py = Math.sin(angle) * dist;
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.closePath();
}

function hexToRgba(hex: string, alpha: number): string {
  const clean = hex.replace('#', '');
  const num = parseInt(clean, 16);
  const r = (num >> 16) & 255;
  const g = (num >> 8) & 255;
  const b = num & 255;
  return `rgba(${r},${g},${b},${alpha})`;
}

export class StageCanvasEngine {
  private canvas: HTMLCanvasElement | null = null;
  private ctx: CanvasRenderingContext2D | null = null;
  private rafId: number | null = null;
  private lastTime = 0;
  private width = 0;
  private height = 0;
  private dpr = 1;

  activeSlot: number | null = null;

  private dragMode: DragMode = 'idle';
  private dragPiece: BlockPiece | null = null;
  private dragCellSize = 38;
  private dragX: SpringState = { value: 0, velocity: 0 };
  private dragY: SpringState = { value: 0, velocity: 0 };
  private dragTargetX = 0;
  private dragTargetY = 0;
  private liftOffset: SpringState = { value: 0, velocity: 0 };
  private targetLiftOffset = 0;
  private dragScale: SpringState = { value: 1, velocity: 0 };
  private targetScale = 1;
  private snapBackDone: (() => void) | null = null;

  private clearingTiles: ClearingTileAnim[] = [];
  private lineFlashes: LineFlashAnim[] = [];
  private particles: ParticleAnim[] = [];
  private popups: PopupAnim[] = [];

  attach(canvas: HTMLCanvasElement | null): void {
    this.canvas = canvas;
    this.ctx = canvas ? canvas.getContext('2d') : null;
    if (canvas) {
      this.resize();
    } else {
      this.stopLoop();
    }
  }

  resize(): void {
    if (!this.canvas || !this.ctx) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = window.innerWidth;
    const h = window.innerHeight;
    if (this.width === w && this.height === h && this.dpr === dpr) return;
    this.width = w;
    this.height = h;
    this.dpr = dpr;
    this.canvas.width = Math.round(w * dpr);
    this.canvas.height = Math.round(h * dpr);
    this.canvas.style.width = `${w}px`;
    this.canvas.style.height = `${h}px`;
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.render();
  }

  beginDrag(
    slot: number,
    piece: BlockPiece,
    clientX: number,
    clientY: number,
    cellSize: number,
    miniScale: number,
    liftOffsetY: number
  ): void {
    this.snapBackDone = null;
    this.activeSlot = slot;
    this.dragMode = 'dragging';
    this.dragPiece = piece;
    this.dragCellSize = cellSize;
    this.dragX = { value: clientX, velocity: 0 };
    this.dragY = { value: clientY, velocity: 0 };
    this.dragTargetX = clientX;
    this.dragTargetY = clientY;
    this.liftOffset = { value: 0, velocity: 0 };
    this.targetLiftOffset = liftOffsetY;
    this.dragScale = { value: miniScale, velocity: 0 };
    this.targetScale = 1;
    this.startLoop();
  }

  updateFinger(clientX: number, clientY: number): void {
    if (this.dragMode !== 'dragging') return;
    this.dragX.value = clientX;
    this.dragY.value = clientY;
    this.dragTargetX = clientX;
    this.dragTargetY = clientY;
    this.startLoop();
  }

  snapBack(
    targetX: number,
    targetY: number,
    miniScale: number,
    onComplete: () => void
  ): void {
    this.activeSlot = null;
    this.dragMode = 'snappingBack';
    this.dragTargetX = targetX;
    this.dragTargetY = targetY;
    this.targetLiftOffset = 0;
    this.targetScale = miniScale;
    this.snapBackDone = onComplete;
    this.startLoop();
  }

  clearDragImmediately(): void {
    this.activeSlot = null;
    this.snapBackDone = null;
    this.dragMode = 'idle';
    this.dragPiece = null;
    this.render();
  }

  clearAllEffects(): void {
    this.clearingTiles = [];
    this.lineFlashes = [];
    this.particles = [];
    this.popups = [];
    this.render();
  }

  spawnClearingTile(cx: number, cy: number, color: BlockColor, cellSize: number): void {
    this.clearingTiles.push({
      color,
      x: cx,
      y: cy,
      cellSize,
      elapsed: 0,
      duration: 0.2,
    });
    this.startLoop();
  }

  spawnLineFlash(
    isRow: boolean,
    index: number,
    boardRect: DOMRect,
    gridRows: number,
    gridCols: number,
    color: string
  ): void {
    if (boardRect.width <= 0 || boardRect.height <= 0) return;
    const stepX = (boardRect.width + BOARD_GAP) / gridCols;
    const stepY = (boardRect.height + BOARD_GAP) / gridRows;
    const cellSize = (isRow ? stepY : stepX) - BOARD_GAP;
    this.lineFlashes.push({
      isRow,
      index,
      boardRect: DOMRect.fromRect({
        x: boardRect.x,
        y: boardRect.y,
        width: boardRect.width,
        height: boardRect.height,
      }),
      gridRows,
      gridCols,
      color,
      cellSize,
      alpha: 1,
      thicknessScale: 1.15,
    });
    this.startLoop();
  }

  spawnBurst(cx: number, cy: number, color: string, count: number): void {
    const kinds: ParticleKind[] = ['sparkle', 'circle', 'square'];
    for (let i = 0; i < count; i++) {
      const angle = Math.random() * Math.PI * 2;
      const speed = 2.0 + Math.random() * 4.2;
      const size = 5 + Math.random() * 5;
      this.particles.push({
        kind: kinds[i % kinds.length],
        color: i === 0 ? '#FFFFFF' : color,
        x: cx,
        y: cy,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 1.6,
        size,
        alpha: 1,
        rotation: Math.random() * Math.PI * 2,
        vr: -0.22 + Math.random() * 0.44,
      });
    }
    this.startLoop();
  }

  spawnCelebrationSparkles(boardRect: DOMRect): void {
    if (boardRect.width <= 0) return;
    const palette = ['#FFE047', '#4EF2FF', '#FF5E6C', '#FFFFFF'];
    for (let i = 0; i < 28; i++) {
      const rx = boardRect.left + Math.random() * boardRect.width;
      const ry = boardRect.top - 30 + Math.random() * (boardRect.height * 0.45 + 30);
      const angle = Math.random() * Math.PI * 2;
      const speed = 1.8 + Math.random() * 4.0;
      const size = 6 + Math.random() * 6;
      const color = palette[Math.floor(Math.random() * palette.length)] ?? '#FFE047';
      this.particles.push({
        kind: 'sparkle',
        color,
        x: rx,
        y: ry,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 2.4,
        size,
        alpha: 1,
        rotation: Math.random() * Math.PI * 2,
        vr: -0.25 + Math.random() * 0.5,
      });
    }
    this.startLoop();
  }

  spawnFloatingPopup(text: string, cx: number, cy: number, color: string): void {
    this.popups.push({
      text,
      color,
      x: cx,
      y: cy,
      alpha: 1,
      scale: 0.85,
    });
    this.startLoop();
  }

  private startLoop(): void {
    if (this.rafId !== null) return;
    this.lastTime = performance.now();
    const tick = (now: number) => {
      this.rafId = null;
      const rawDt = (now - this.lastTime) / 1000;
      this.lastTime = now;
      const dt = Math.min(Math.max(rawDt, 1 / 240), 1 / 30);

      const keepGoing = this.stepFrame(dt);
      this.render();

      if (keepGoing) {
        this.rafId = requestAnimationFrame(tick);
      }
    };
    this.rafId = requestAnimationFrame(tick);
  }

  private stopLoop(): void {
    if (this.rafId !== null) {
      cancelAnimationFrame(this.rafId);
      this.rafId = null;
    }
  }

  private stepFrame(dt: number): boolean {
    const step = dt * 60;
    let needsMore = false;

    if (this.dragMode === 'dragging') {
      stepSpring(this.liftOffset, this.targetLiftOffset, 740, 44, dt);
      stepSpring(this.dragScale, this.targetScale, 740, 44, dt);
      if (
        Math.abs(this.targetLiftOffset - this.liftOffset.value) > 0.1 ||
        Math.abs(this.liftOffset.velocity) > 0.5 ||
        Math.abs(this.targetScale - this.dragScale.value) > 0.001 ||
        Math.abs(this.dragScale.velocity) > 0.01
      ) {
        needsMore = true;
      } else {
        this.liftOffset.value = this.targetLiftOffset;
        this.dragScale.value = this.targetScale;
      }
    } else if (this.dragMode === 'snappingBack') {
      stepSpring(this.dragX, this.dragTargetX, 520, 38, dt);
      stepSpring(this.dragY, this.dragTargetY, 520, 38, dt);
      stepSpring(this.liftOffset, this.targetLiftOffset, 520, 38, dt);
      stepSpring(this.dragScale, this.targetScale, 520, 38, dt);

      const dist = Math.hypot(
        this.dragTargetX - this.dragX.value,
        this.dragTargetY - this.dragY.value
      );
      const speed = Math.hypot(this.dragX.velocity, this.dragY.velocity);
      if (
        dist < 0.8 &&
        speed < 10 &&
        Math.abs(this.liftOffset.value - this.targetLiftOffset) < 0.8 &&
        Math.abs(this.dragScale.value - this.targetScale) < 0.01
      ) {
        const done = this.snapBackDone;
        this.snapBackDone = null;
        this.dragMode = 'idle';
        this.dragPiece = null;
        done?.();
      } else {
        needsMore = true;
      }
    }

    if (this.clearingTiles.length > 0) {
      for (let i = this.clearingTiles.length - 1; i >= 0; i--) {
        const item = this.clearingTiles[i];
        item.elapsed += dt;
        if (item.elapsed >= item.duration) {
          this.clearingTiles.splice(i, 1);
        }
      }
      if (this.clearingTiles.length > 0) needsMore = true;
    }

    if (this.lineFlashes.length > 0) {
      const alphaDecay = Math.pow(0.85, step);
      const scaleDecay = Math.pow(0.95, step);
      for (let i = this.lineFlashes.length - 1; i >= 0; i--) {
        const f = this.lineFlashes[i];
        f.alpha *= alphaDecay;
        f.thicknessScale *= scaleDecay;
        if (f.alpha < 0.03) {
          this.lineFlashes.splice(i, 1);
        }
      }
      if (this.lineFlashes.length > 0) needsMore = true;
    }

    if (this.particles.length > 0) {
      const vxDrag = Math.pow(0.985, step);
      const alphaDecay = Math.pow(0.93, step);
      for (let i = this.particles.length - 1; i >= 0; i--) {
        const p = this.particles[i];
        p.x += p.vx * step;
        p.y += p.vy * step;
        p.vy += 0.2 * step;
        p.vx *= vxDrag;
        p.rotation += p.vr * step;
        p.alpha *= alphaDecay;
        if (p.alpha < 0.04) {
          this.particles.splice(i, 1);
        }
      }
      if (this.particles.length > 0) needsMore = true;
    }

    if (this.popups.length > 0) {
      const alphaDecay = Math.pow(0.95, step);
      for (let i = this.popups.length - 1; i >= 0; i--) {
        const pop = this.popups[i];
        pop.y -= 1.3 * step;
        pop.alpha *= alphaDecay;
        pop.scale = Math.min(1.18, pop.scale + 0.025 * step);
        if (pop.alpha < 0.04) {
          this.popups.splice(i, 1);
        }
      }
      if (this.popups.length > 0) needsMore = true;
    }

    return needsMore;
  }

  private render(): void {
    const ctx = this.ctx;
    if (!ctx) return;
    ctx.clearRect(0, 0, this.width, this.height);

    // 1. Line flashes (supports arbitrary rows x cols)
    for (const f of this.lineFlashes) {
      const stepX = (f.boardRect.width + BOARD_GAP) / f.gridCols;
      const stepY = (f.boardRect.height + BOARD_GAP) / f.gridRows;
      const cell = (f.isRow ? stepY : stepX) - BOARD_GAP;
      const thickness = Math.max(4, cell * f.thicknessScale);

      ctx.save();
      ctx.globalAlpha = f.alpha;

      let rx: number;
      let ry: number;
      let rw: number;
      let rh: number;
      let cx: number;
      let cy: number;
      let cw: number;
      let ch: number;

      if (f.isRow) {
        const midY = f.boardRect.top + f.index * stepY + cell / 2;
        rx = f.boardRect.left;
        ry = midY - thickness / 2;
        rw = f.boardRect.width;
        rh = thickness;
        cx = rx;
        cy = ry + rh * 0.28;
        cw = rw;
        ch = rh * 0.44;
      } else {
        const midX = f.boardRect.left + f.index * stepX + cell / 2;
        rx = midX - thickness / 2;
        ry = f.boardRect.top;
        rw = thickness;
        rh = f.boardRect.height;
        cx = rx + rw * 0.28;
        cy = ry;
        cw = rw * 0.44;
        ch = rh;
      }

      drawRoundedRectPath(ctx, rx, ry, rw, rh, 8);
      ctx.fillStyle = hexToRgba(f.color, 0.55);
      ctx.fill();

      drawRoundedRectPath(ctx, cx, cy, cw, ch, 6);
      ctx.fillStyle = 'rgba(255,255,255,0.92)';
      ctx.fill();
      ctx.restore();
    }

    // 2. Clearing tiles
    for (const item of this.clearingTiles) {
      const t = Math.min(1, item.elapsed / item.duration);
      const ease = 1 - Math.pow(1 - t, 3);
      const scale = 1.06 + (0.15 - 1.06) * ease;
      const alpha = 1 - ease;
      ctx.save();
      ctx.globalAlpha = alpha;
      ctx.translate(item.x, item.y);
      ctx.scale(scale, scale);
      drawTile(
        ctx,
        item.color,
        -item.cellSize / 2,
        -item.cellSize / 2,
        item.cellSize,
        6,
        true
      );
      ctx.restore();
    }

    // 3. Particles
    for (const p of this.particles) {
      ctx.save();
      ctx.globalAlpha = p.alpha;
      ctx.translate(p.x, p.y);
      ctx.rotate(p.rotation);

      ctx.fillStyle = hexToRgba(p.color, 0.28);
      ctx.beginPath();
      ctx.arc(0, 0, p.size * 1.1, 0, Math.PI * 2);
      ctx.fill();

      if (p.kind === 'sparkle') {
        drawSparklePath(ctx, p.size * 0.95);
        ctx.fillStyle = p.color;
        ctx.fill();

        drawSparklePath(ctx, p.size * 0.52);
        ctx.fillStyle = '#FFFFFF';
        ctx.fill();
      } else if (p.kind === 'circle') {
        ctx.fillStyle = p.color;
        ctx.beginPath();
        ctx.arc(0, 0, p.size * 0.5, 0, Math.PI * 2);
        ctx.fill();
      } else {
        drawRoundedRectPath(ctx, -p.size * 0.5, -p.size * 0.5, p.size, p.size, 2.5);
        ctx.fillStyle = p.color;
        ctx.fill();
      }
      ctx.restore();
    }

    // 4. Floating score popups
    for (const pop of this.popups) {
      ctx.save();
      ctx.globalAlpha = pop.alpha;
      ctx.translate(pop.x, pop.y);
      ctx.scale(pop.scale, pop.scale);
      ctx.font =
        '900 26px ui-rounded, "SF Pro Rounded", "Nunito", system-ui, sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';

      ctx.save();
      ctx.shadowColor = hexToRgba(pop.color, 0.85);
      ctx.shadowBlur = 12;
      ctx.fillStyle = pop.color;
      ctx.fillText(pop.text, 0, 0);
      ctx.restore();

      ctx.save();
      ctx.shadowColor = 'rgba(0,0,0,0.75)';
      ctx.shadowBlur = 5;
      ctx.shadowOffsetY = 2;
      const textGrad = ctx.createLinearGradient(0, -14, 0, 14);
      textGrad.addColorStop(0, '#FFFFFF');
      textGrad.addColorStop(1, pop.color);
      ctx.fillStyle = textGrad;
      ctx.fillText(pop.text, 0, 0);
      ctx.restore();

      ctx.restore();
    }

    // 5. Dragged piece
    if (this.dragPiece && this.dragMode !== 'idle') {
      const piece = this.dragPiece;
      const rows = piece.shape.length;
      const cols = piece.shape[0]?.length ?? 0;
      const cs = this.dragCellSize;
      const step = cs + BOARD_GAP;
      const pieceW = cols * step - BOARD_GAP;
      const pieceH = rows * step - BOARD_GAP;
      const spec = COLOR_PALETTE[piece.color];

      ctx.save();
      ctx.translate(this.dragX.value, this.dragY.value - this.liftOffset.value);
      ctx.scale(this.dragScale.value, this.dragScale.value);
      ctx.translate(-pieceW / 2, -pieceH / 2);

      ctx.save();
      ctx.shadowColor = hexToRgba(spec.flat, 0.42);
      ctx.shadowBlur = 14;
      ctx.shadowOffsetY = 4;
      for (let r = 0; r < rows; r++) {
        for (let c = 0; c < cols; c++) {
          if (piece.shape[r][c] === 1) {
            drawRoundedRectPath(ctx, c * step, r * step, cs, cs, 6);
            ctx.fillStyle = spec.flat;
            ctx.fill();
          }
        }
      }
      ctx.restore();

      ctx.save();
      ctx.shadowColor = 'rgba(0,0,0,0.42)';
      ctx.shadowBlur = 10;
      ctx.shadowOffsetY = 7;
      for (let r = 0; r < rows; r++) {
        for (let c = 0; c < cols; c++) {
          if (piece.shape[r][c] === 1) {
            drawRoundedRectPath(ctx, c * step, r * step, cs, cs, 6);
            ctx.fillStyle = spec.bottom;
            ctx.fill();
          }
        }
      }
      ctx.restore();

      for (let r = 0; r < rows; r++) {
        for (let c = 0; c < cols; c++) {
          if (piece.shape[r][c] === 1) {
            drawTile(ctx, piece.color, c * step, r * step, cs, 6, false);
          }
        }
      }
      ctx.restore();
    }
  }
}
