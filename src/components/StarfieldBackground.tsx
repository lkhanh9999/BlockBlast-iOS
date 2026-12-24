interface StarSpec {
  x: number;
  y: number;
  size: number;
  duration: number;
  delay: number;
  color: string;
}

const STAR_SPECS: StarSpec[] = [
  { x: 0.08, y: 0.07, size: 3.0, duration: 1.9, delay: 0.0, color: '#FFFFFF' },
  { x: 0.22, y: 0.14, size: 2.2, duration: 2.4, delay: 0.5, color: '#4EF2FF' },
  { x: 0.42, y: 0.05, size: 2.8, duration: 2.1, delay: 0.2, color: '#FFE047' },
  { x: 0.68, y: 0.09, size: 2.0, duration: 2.7, delay: 0.8, color: '#FFFFFF' },
  { x: 0.89, y: 0.06, size: 3.2, duration: 1.8, delay: 0.3, color: '#4EF2FF' },
  { x: 0.93, y: 0.22, size: 2.4, duration: 2.3, delay: 1.1, color: '#FFFFFF' },
  { x: 0.05, y: 0.28, size: 2.6, duration: 2.5, delay: 0.4, color: '#FFE047' },
  { x: 0.14, y: 0.48, size: 2.0, duration: 2.8, delay: 0.9, color: '#FFFFFF' },
  { x: 0.91, y: 0.52, size: 2.8, duration: 2.0, delay: 0.6, color: '#4EF2FF' },
  { x: 0.07, y: 0.72, size: 3.0, duration: 2.2, delay: 1.2, color: '#C06CFF' },
  { x: 0.85, y: 0.74, size: 2.5, duration: 2.6, delay: 0.1, color: '#FFE047' },
  { x: 0.24, y: 0.88, size: 2.2, duration: 2.1, delay: 0.7, color: '#FFFFFF' },
  { x: 0.52, y: 0.93, size: 2.8, duration: 2.4, delay: 0.3, color: '#4EF2FF' },
  { x: 0.78, y: 0.90, size: 2.4, duration: 1.9, delay: 1.0, color: '#FFFFFF' },
  { x: 0.35, y: 0.20, size: 1.8, duration: 2.9, delay: 0.4, color: '#FFFFFF' },
  { x: 0.74, y: 0.18, size: 2.2, duration: 2.2, delay: 0.7, color: '#FFE047' },
];

export function StarfieldBackground() {
  return (
    <div
      className="fixed inset-0 pointer-events-none overflow-hidden"
      style={{
        background: 'linear-gradient(180deg, #1F366E 0%, #122249 50%, #0A1328 100%)',
      }}
      aria-hidden="true"
    >
      <div
        className="absolute inset-0"
        style={{
          background:
            'radial-gradient(ellipse 70% 45% at 50% 0%, rgba(50, 215, 255, 0.14) 0%, transparent 100%)',
        }}
      />
      {STAR_SPECS.map((star, idx) => {
        const halo = star.size * 2.6;
        return (
          <div
            key={idx}
            className="absolute rounded-full flex items-center justify-center"
            style={{
              left: `${star.x * 100}%`,
              top: `${star.y * 100}%`,
              width: halo,
              height: halo,
              animation: `bb-twinkle ${star.duration * 2}s ease-in-out ${star.delay}s infinite`,
            }}
          >
            <div
              className="absolute inset-0 rounded-full"
              style={{
                backgroundColor: star.color,
                opacity: 0.26,
              }}
            />
            <div
              className="relative rounded-full"
              style={{
                width: star.size,
                height: star.size,
                backgroundColor: star.color,
              }}
            />
          </div>
        );
      })}
    </div>
  );
}
