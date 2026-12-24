const SAMPLE_RATE = 22050;

function mixSweep(
  buffer: Float32Array,
  startTime: number,
  duration: number,
  startFreq: number,
  endFreq: number,
  volume: number,
  harmonic: number
): void {
  const startIdx = Math.floor(startTime * SAMPLE_RATE);
  const count = Math.max(1, Math.floor(duration * SAMPLE_RATE));
  const attackSamples = Math.max(1, Math.floor(0.004 * SAMPLE_RATE));
  let phase = 0;

  for (let i = 0; i < count; i++) {
    const idx = startIdx + i;
    if (idx >= buffer.length) break;

    const progress = i / count;
    const freq = startFreq + (endFreq - startFreq) * progress;
    phase += (2 * Math.PI * freq) / SAMPLE_RATE;

    const attack = Math.min(1, i / attackSamples);
    const decay = Math.pow(1 - progress, 1.6);
    const wave = Math.sin(phase) + harmonic * Math.sin(phase * 2);

    buffer[idx] += wave * attack * decay * volume;
  }
}

function makePickup(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.08));
  mixSweep(buf, 0, 0.065, 340, 760, 0.28, 0.2);
  return buf;
}

function makePlace(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.1));
  mixSweep(buf, 0, 0.085, 290, 135, 0.42, 0.3);
  mixSweep(buf, 0, 0.018, 950, 320, 0.16, 0);
  return buf;
}

function makeInvalidDrop(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.2));
  mixSweep(buf, 0, 0.08, 210, 155, 0.24, 0.15);
  mixSweep(buf, 0.07, 0.1, 165, 115, 0.22, 0.15);
  return buf;
}

function makeClear(level: number): Float32Array {
  const scale = [523.25, 587.33, 659.25, 698.46, 783.99, 880.0];
  const base = scale[Math.min(Math.max(level - 1, 0), scale.length - 1)];
  const ratios = level >= 2 ? [1.0, 1.25, 1.5, 2.0] : [1.0, 1.25, 1.5];

  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.45));
  ratios.forEach((ratio, idx) => {
    const start = idx * 0.055;
    const freq = base * ratio;
    mixSweep(buf, start, 0.18, freq, freq * 1.01, 0.24, 0.35);
  });
  return buf;
}

function makeTraySpawn(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.22));
  const notes = [523.25, 659.25, 783.99];
  notes.forEach((freq, i) => {
    mixSweep(buf, i * 0.045, 0.06, freq * 0.92, freq, 0.16, 0.2);
  });
  return buf;
}

function makeNewRecord(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.65));
  const notes: [number, number, number][] = [
    [0.0, 0.11, 523.25],
    [0.09, 0.11, 659.25],
    [0.18, 0.11, 783.99],
    [0.27, 0.32, 1046.5],
  ];
  for (const [start, dur, freq] of notes) {
    mixSweep(buf, start, dur, freq, freq, 0.26, 0.35);
  }
  return buf;
}

function makeButtonTap(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.05));
  mixSweep(buf, 0, 0.035, 700, 980, 0.16, 0.1);
  return buf;
}

function makeGameOver(): Float32Array {
  const buf = new Float32Array(Math.floor(SAMPLE_RATE * 0.95));
  const wahs: [number, number, number, number][] = [
    [0.0, 0.16, 349.23, 329.63],
    [0.17, 0.16, 329.63, 311.13],
    [0.34, 0.16, 311.13, 293.66],
    [0.51, 0.4, 293.66, 210.0],
  ];
  for (const [start, dur, f1, f2] of wahs) {
    mixSweep(buf, start, dur, f1, f2, 0.25, 0.25);
  }
  return buf;
}

class SoundEngine {
  private ctx: AudioContext | null = null;
  private buffers = new Map<string, AudioBuffer>();
  private pcmCache = new Map<string, Float32Array>();

  constructor() {
    this.pcmCache.set('pickup', makePickup());
    this.pcmCache.set('place', makePlace());
    this.pcmCache.set('invalidDrop', makeInvalidDrop());
    this.pcmCache.set('traySpawn', makeTraySpawn());
    this.pcmCache.set('newRecord', makeNewRecord());
    this.pcmCache.set('buttonTap', makeButtonTap());
    this.pcmCache.set('gameOver', makeGameOver());
    for (let lvl = 1; lvl <= 8; lvl++) {
      this.pcmCache.set(`clear_${lvl}`, makeClear(lvl));
    }
  }

  private ensureContext(): AudioContext | null {
    if (typeof window === 'undefined') return null;
    if (!this.ctx) {
      const AudioCtx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      if (!AudioCtx) return null;
      this.ctx = new AudioCtx();
      this.pcmCache.forEach((pcm, key) => {
        if (!this.ctx) return;
        const audioBuf = this.ctx.createBuffer(1, pcm.length, SAMPLE_RATE);
        const channel = audioBuf.getChannelData(0);
        for (let i = 0; i < pcm.length; i++) {
          channel[i] = Math.max(-1, Math.min(1, pcm[i]));
        }
        this.buffers.set(key, audioBuf);
      });
    }
    if (this.ctx.state === 'suspended') {
      this.ctx.resume().catch(() => {});
    }
    return this.ctx;
  }

  private play(key: string): void {
    const ctx = this.ensureContext();
    if (!ctx) return;
    const buffer = this.buffers.get(key);
    if (!buffer) return;
    const source = ctx.createBufferSource();
    source.buffer = buffer;
    source.connect(ctx.destination);
    source.start();
  }

  unlock(): void {
    this.ensureContext();
  }

  pickup(): void {
    this.play('pickup');
  }

  place(): void {
    this.play('place');
  }

  invalidDrop(): void {
    this.play('invalidDrop');
  }

  traySpawn(): void {
    this.play('traySpawn');
  }

  newRecord(): void {
    this.play('newRecord');
  }

  buttonTap(): void {
    this.play('buttonTap');
  }

  gameOver(): void {
    this.play('gameOver');
  }

  clear(level: number): void {
    const clamped = Math.min(Math.max(level, 1), 8);
    this.play(`clear_${clamped}`);
  }
}

export const soundEngine = new SoundEngine();
