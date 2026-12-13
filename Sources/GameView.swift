import SwiftUI
import AVFoundation
import UIKit
import QuartzCore

enum BlockColor: Int, CaseIterable, Codable {
    case red = 0, orange, yellow, green, cyan, blue, purple

    var gradient: LinearGradient {
        let pair: (Color, Color)
        switch self {
        case .red:    pair = (Color(hex: 0xFF5E6C), Color(hex: 0xD92638))
        case .orange: pair = (Color(hex: 0xFFA033), Color(hex: 0xE66A00))
        case .yellow: pair = (Color(hex: 0xFFE047), Color(hex: 0xE0A800))
        case .green:  pair = (Color(hex: 0x4CD964), Color(hex: 0x1E9E35))
        case .cyan:   pair = (Color(hex: 0x32D7FF), Color(hex: 0x0095CC))
        case .blue:   pair = (Color(hex: 0x4B8BFF), Color(hex: 0x1C54D4))
        case .purple: pair = (Color(hex: 0xC06CFF), Color(hex: 0x8429D6))
        }
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var flatColor: Color {
        switch self {
        case .red:    return Color(hex: 0xFF5E6C)
        case .orange: return Color(hex: 0xFFA033)
        case .yellow: return Color(hex: 0xFFE047)
        case .green:  return Color(hex: 0x4CD964)
        case .cyan:   return Color(hex: 0x32D7FF)
        case .blue:   return Color(hex: 0x4B8BFF)
        case .purple: return Color(hex: 0xC06CFF)
        }
    }
}

struct BlockPiece: Codable, Equatable {
    let shape: [[Int]]
    let color: BlockColor
    var rows: Int { shape.count }
    var cols: Int { shape.first?.count ?? 0 }
}

struct GridPos: Hashable {
    let r: Int
    let c: Int
}

enum ParticleKind {
    case circle
    case sparkle
    case square
}

struct Particle: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var size: CGFloat
    var alpha: Double
    var rotation: Double
    var vr: Double
    let color: Color
    let kind: ParticleKind
}

struct LineFlash: Identifiable {
    let id = UUID()
    let isRow: Bool
    let index: Int
    var alpha: Double
    var thicknessScale: CGFloat
    let color: Color
}

struct FloatingPopup: Identifiable {
    let id = UUID()
    let text: String
    var x: CGFloat
    var y: CGFloat
    var alpha: Double
    var scale: CGFloat
    let color: Color
}

struct SavedState: Codable {
    let board: [[Int?]]
    let tray: [BlockPiece?]
    let score: Int
    let combo: Int
    let movesWithoutClear: Int
}

// MARK: - Pre-baked Low-Latency SoundEngine

@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    private enum SoundKey: Hashable {
        case pickup
        case place
        case invalidDrop
        case traySpawn
        case newRecord
        case buttonTap
        case gameOver
        case clear(Int)
    }

    private var cachedPlayers: [SoundKey: AVAudioPlayer] = [:]
    private var cachedWavData: [SoundKey: Data] = [:]
    private var overflowPlayers: [AVAudioPlayer] = []
    private let sampleRate = 22050

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        prebakeAllSounds()
    }

    func pickup() { play(.pickup) }
    func place() { play(.place) }
    func invalidDrop() { play(.invalidDrop) }
    func traySpawn() { play(.traySpawn) }
    func newRecord() { play(.newRecord) }
    func buttonTap() { play(.buttonTap) }
    func gameOver() { play(.gameOver) }

    func clear(level: Int) {
        let clamped = min(max(level, 1), 8)
        play(.clear(clamped))
    }

    private func play(_ key: SoundKey) {
        if let player = cachedPlayers[key], !player.isPlaying {
            player.currentTime = 0
            player.play()
            return
        }
        if let data = cachedWavData[key], let player = try? AVAudioPlayer(data: data) {
            player.prepareToPlay()
            overflowPlayers.removeAll { !$0.isPlaying }
            overflowPlayers.append(player)
            player.play()
        }
    }

    private func prebakeAllSounds() {
        let rate = sampleRate
        DispatchQueue.global(qos: .userInitiated).async {
            var encoded: [SoundKey: Data] = [:]

            encoded[.pickup] = Self.makePickup(sampleRate: rate)
            encoded[.place] = Self.makePlace(sampleRate: rate)
            encoded[.invalidDrop] = Self.makeInvalidDrop(sampleRate: rate)
            encoded[.traySpawn] = Self.makeTraySpawn(sampleRate: rate)
            encoded[.newRecord] = Self.makeNewRecord(sampleRate: rate)
            encoded[.buttonTap] = Self.makeButtonTap(sampleRate: rate)
            encoded[.gameOver] = Self.makeGameOver(sampleRate: rate)
            for lvl in 1...8 {
                encoded[.clear(lvl)] = Self.makeClear(level: lvl, sampleRate: rate)
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.cachedWavData = encoded
                for (key, data) in encoded {
                    if let player = try? AVAudioPlayer(data: data) {
                        player.prepareToPlay()
                        self.cachedPlayers[key] = player
                    }
                }
            }
        }
    }

    nonisolated private static func makePickup(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.08))
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0, duration: 0.065, startFreq: 340, endFreq: 760, volume: 0.28, harmonic: 0.2)
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makePlace(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.10))
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0, duration: 0.085, startFreq: 290, endFreq: 135, volume: 0.42, harmonic: 0.3)
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0, duration: 0.018, startFreq: 950, endFreq: 320, volume: 0.16, harmonic: 0.0)
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeInvalidDrop(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.20))
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0.00, duration: 0.08, startFreq: 210, endFreq: 155, volume: 0.24, harmonic: 0.15)
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0.07, duration: 0.10, startFreq: 165, endFreq: 115, volume: 0.22, harmonic: 0.15)
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeClear(level: Int, sampleRate: Int) -> Data {
        let scale: [Double] = [523.25, 587.33, 659.25, 698.46, 783.99, 880.00]
        let base = scale[min(max(level - 1, 0), scale.count - 1)]
        let ratios: [Double] = level >= 2 ? [1.0, 1.25, 1.5, 2.0] : [1.0, 1.25, 1.5]

        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.45))
        for (idx, ratio) in ratios.enumerated() {
            let start = Double(idx) * 0.055
            let freq = base * ratio
            mixSweep(into: &buf, sampleRate: sampleRate, startTime: start, duration: 0.18, startFreq: freq, endFreq: freq * 1.01, volume: 0.24, harmonic: 0.35)
        }
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeTraySpawn(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.22))
        let notes: [Double] = [523.25, 659.25, 783.99]
        for (i, freq) in notes.enumerated() {
            mixSweep(into: &buf, sampleRate: sampleRate, startTime: Double(i) * 0.045, duration: 0.06, startFreq: freq * 0.92, endFreq: freq, volume: 0.16, harmonic: 0.2)
        }
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeNewRecord(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.65))
        let notes: [(Double, Double, Double)] = [
            (0.00, 0.11, 523.25),
            (0.09, 0.11, 659.25),
            (0.18, 0.11, 783.99),
            (0.27, 0.32, 1046.50)
        ]
        for (start, dur, freq) in notes {
            mixSweep(into: &buf, sampleRate: sampleRate, startTime: start, duration: dur, startFreq: freq, endFreq: freq, volume: 0.26, harmonic: 0.35)
        }
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeButtonTap(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.05))
        mixSweep(into: &buf, sampleRate: sampleRate, startTime: 0, duration: 0.035, startFreq: 700, endFreq: 980, volume: 0.16, harmonic: 0.1)
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func makeGameOver(sampleRate: Int) -> Data {
        var buf = [Double](repeating: 0, count: Int(Double(sampleRate) * 0.95))
        let wahs: [(Double, Double, Double, Double)] = [
            (0.00, 0.16, 349.23, 329.63),
            (0.17, 0.16, 329.63, 311.13),
            (0.34, 0.16, 311.13, 293.66),
            (0.51, 0.40, 293.66, 210.00)
        ]
        for (start, dur, f1, f2) in wahs {
            mixSweep(into: &buf, sampleRate: sampleRate, startTime: start, duration: dur, startFreq: f1, endFreq: f2, volume: 0.25, harmonic: 0.25)
        }
        return encodeWav(buf, sampleRate: sampleRate)
    }

    nonisolated private static func mixSweep(
        into buffer: inout [Double],
        sampleRate: Int,
        startTime: Double,
        duration: Double,
        startFreq: Double,
        endFreq: Double,
        volume: Double,
        harmonic: Double
    ) {
        let startIdx = Int(startTime * Double(sampleRate))
        let count = max(1, Int(duration * Double(sampleRate)))
        let attackSamples = max(1, Int(0.004 * Double(sampleRate)))
        var phase = 0.0

        for i in 0..<count {
            let idx = startIdx + i
            guard idx < buffer.count else { break }

            let progress = Double(i) / Double(count)
            let freq = startFreq + (endFreq - startFreq) * progress
            phase += 2.0 * .pi * freq / Double(sampleRate)

            let attack = min(1.0, Double(i) / Double(attackSamples))
            let decay = pow(1.0 - progress, 1.6)
            let wave = sin(phase) + harmonic * sin(phase * 2.0)

            buffer[idx] += wave * attack * decay * volume
        }
    }

    nonisolated private static func encodeWav(_ buffer: [Double], sampleRate: Int) -> Data {
        var data = Data(capacity: 44 + buffer.count * 2)
        func appendUInt32(_ val: UInt32) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ val: UInt16) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendInt16(_ val: Int16) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        let dataSize = UInt32(buffer.count * 2)
        data.append("RIFF".data(using: .ascii)!)
        appendUInt32(36 + dataSize)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        appendUInt32(16)
        appendUInt16(1)
        appendUInt16(1)
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * 2))
        appendUInt16(2)
        appendUInt16(16)
        data.append("data".data(using: .ascii)!)
        appendUInt32(dataSize)

        for sample in buffer {
            let clamped = max(-1.0, min(1.0, sample))
            appendInt16(Int16(clamped * Double(Int16.max)))
        }
        return data
    }
}

// MARK: - Isolated 60-120fps Drag Overlay State

@MainActor
final class DragOverlayController: ObservableObject {
    @Published var piece: BlockPiece? = nil
    @Published var fingerLocal: CGPoint = .zero
    @Published var liftOffset: CGFloat = 0
    @Published var pickupScale: CGFloat = 1.0

    var activeSlot: Int? = nil
    private var returnToken: UUID? = nil

    func beginDrag(slot: Int, piece: BlockPiece, fingerLocal: CGPoint, miniScale: CGFloat) {
        returnToken = nil
        activeSlot = slot
        self.piece = piece
        self.fingerLocal = fingerLocal
        self.liftOffset = 0
        self.pickupScale = miniScale

        withAnimation(.spring(response: 0.14, dampingFraction: 0.80)) {
            self.liftOffset = GameViewModel.fingerOffsetY
            self.pickupScale = 1.0
        }
    }

    func updateFinger(local: CGPoint) {
        fingerLocal = local
    }

    func clearImmediately() {
        returnToken = nil
        activeSlot = nil
        piece = nil
        liftOffset = 0
        pickupScale = 1.0
    }

    func snapBack(to targetLocal: CGPoint, miniScale: CGFloat, onComplete: @escaping () -> Void) {
        let token = UUID()
        returnToken = token
        activeSlot = nil

        withAnimation(.spring(response: 0.19, dampingFraction: 0.84)) {
            self.fingerLocal = targetLocal
            self.liftOffset = 0
            self.pickupScale = miniScale
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) { [weak self] in
            guard let self, self.returnToken == token else { return }
            self.piece = nil
            self.returnToken = nil
            onComplete()
        }
    }
}

// MARK: - Isolated 60-120fps CADisplayLink Effects Controller

@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var owner: EffectsController?
    @objc func tick(_ link: CADisplayLink) {
        owner?.handleDisplayLink(link)
    }
}

@MainActor
final class EffectsController: ObservableObject {
    @Published var particles: [Particle] = []
    @Published var lineFlashes: [LineFlash] = []
    @Published var floatingPopups: [FloatingPopup] = []

    private var displayLink: CADisplayLink?
    private let proxy = DisplayLinkProxy()

    init() {
        proxy.owner = self
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    deinit {
        displayLink?.invalidate()
    }

    func clearAll() {
        particles.removeAll()
        lineFlashes.removeAll()
        floatingPopups.removeAll()
        displayLink?.isPaused = true
    }

    func addLineFlash(_ flash: LineFlash) {
        lineFlashes.append(flash)
        resumeDisplayLink()
    }

    func addFloatingPopup(_ popup: FloatingPopup) {
        floatingPopups.append(popup)
        resumeDisplayLink()
    }

    func spawnBurst(at center: CGPoint, color: Color, count: Int = 6) {
        let kinds: [ParticleKind] = [.sparkle, .circle, .square]
        for i in 0..<count {
            let angle = Double.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 2.0...6.2)
            particles.append(Particle(
                x: center.x,
                y: center.y,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed - 1.6,
                size: CGFloat.random(in: 5...10),
                alpha: 1.0,
                rotation: Double.random(in: 0...(2 * .pi)),
                vr: Double.random(in: -0.22...0.22),
                color: i == 0 ? .white : color,
                kind: kinds[i % kinds.count]
            ))
        }
        resumeDisplayLink()
    }

    func spawnCelebrationSparkles(in boardFrame: CGRect) {
        guard boardFrame.width > 0 else { return }
        let goldPalette: [Color] = [Color(hex: 0xFFE047), Color(hex: 0x4EF2FF), Color(hex: 0xFF5E6C), .white]
        for _ in 0..<28 {
            let rx = CGFloat.random(in: boardFrame.minX...boardFrame.maxX)
            let ry = CGFloat.random(in: (boardFrame.minY - 30)...(boardFrame.minY + boardFrame.height * 0.45))
            let angle = Double.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 1.8...5.8)
            particles.append(Particle(
                x: rx,
                y: ry,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed - 2.4,
                size: CGFloat.random(in: 6...12),
                alpha: 1.0,
                rotation: Double.random(in: 0...(2 * .pi)),
                vr: Double.random(in: -0.25...0.25),
                color: goldPalette.randomElement() ?? .yellow,
                kind: .sparkle
            ))
        }
        resumeDisplayLink()
    }

    private func resumeDisplayLink() {
        displayLink?.isPaused = false
    }

    fileprivate func handleDisplayLink(_ link: CADisplayLink) {
        let rawDt = link.targetTimestamp - link.timestamp
        let dt = min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0)
        let step = CGFloat(dt * 60.0)
        let dStep = Double(step)

        if !particles.isEmpty {
            let vxDrag = pow(0.985, step)
            let alphaDecay = pow(0.93, dStep)
            for i in particles.indices {
                particles[i].x += particles[i].vx * step
                particles[i].y += particles[i].vy * step
                particles[i].vy += 0.20 * step
                particles[i].vx *= vxDrag
                particles[i].rotation += particles[i].vr * dStep
                particles[i].alpha *= alphaDecay
            }
            particles.removeAll { $0.alpha < 0.04 }
        }

        if !lineFlashes.isEmpty {
            let alphaDecay = pow(0.85, dStep)
            let scaleDecay = pow(0.95, step)
            for i in lineFlashes.indices {
                lineFlashes[i].alpha *= alphaDecay
                lineFlashes[i].thicknessScale *= scaleDecay
            }
            lineFlashes.removeAll { $0.alpha < 0.03 }
        }

        if !floatingPopups.isEmpty {
            let alphaDecay = pow(0.95, dStep)
            for i in floatingPopups.indices {
                floatingPopups[i].y -= 1.3 * step
                floatingPopups[i].alpha *= alphaDecay
                floatingPopups[i].scale = min(1.18, floatingPopups[i].scale + 0.025 * step)
            }
            floatingPopups.removeAll { $0.alpha < 0.04 }
        }

        if particles.isEmpty && lineFlashes.isEmpty && floatingPopups.isEmpty {
            displayLink?.isPaused = true
        }
    }
}

// MARK: - GameViewModel (Only updates on cell snap / placement / game state)

@MainActor
final class GameViewModel: ObservableObject {
    static let gridSize = 8
    static let boardGap: CGFloat = 4
    static let fingerOffsetY: CGFloat = 88

    private let shapes: [[[Int]]] = [
        [[1]],
        [[1, 1]], [[1], [1]],
        [[1, 1, 1]], [[1], [1], [1]],
        [[1, 1, 1, 1]], [[1], [1], [1], [1]],
        [[1, 1, 1, 1, 1]], [[1], [1], [1], [1], [1]],
        [[1, 1], [1, 1]],
        [[1, 1, 1], [1, 1, 1], [1, 1, 1]],
        [[1, 1, 1], [1, 1, 1]], [[1, 1], [1, 1], [1, 1]],
        [[1, 0], [1, 1]], [[0, 1], [1, 1]], [[1, 1], [1, 0]], [[1, 1], [0, 1]],
        [[1, 0, 0], [1, 0, 0], [1, 1, 1]], [[0, 0, 1], [0, 0, 1], [1, 1, 1]],
        [[1, 1, 1], [1, 0, 0], [1, 0, 0]], [[1, 1, 1], [0, 0, 1], [0, 0, 1]],
        [[1, 0], [1, 0], [1, 1]], [[0, 1], [0, 1], [1, 1]],
        [[1, 1, 1], [1, 0, 0]], [[1, 1, 1], [0, 0, 1]],
        [[1, 1, 1], [0, 1, 0]], [[0, 1, 0], [1, 1, 1]],
        [[1, 0], [1, 1], [1, 0]], [[0, 1], [1, 1], [0, 1]],
        [[1, 1, 0], [0, 1, 1]], [[0, 1, 1], [1, 1, 0]],
        [[1, 0], [1, 1], [0, 1]], [[0, 1], [1, 1], [1, 0]]
    ]

    @Published var board: [[BlockColor?]] = Array(
        repeating: Array(repeating: nil, count: gridSize),
        count: gridSize
    )
    @Published var tray: [BlockPiece?] = [nil, nil, nil]
    @Published var score: Int = 0
    @Published var bestScore: Int = UserDefaults.standard.integer(forKey: "bb_best")
    @Published var combo: Int = 0
    @Published var soundOn: Bool = UserDefaults.standard.object(forKey: "bb_sound") as? Bool ?? true
    @Published var isGameOver: Bool = false

    @Published var boardFrame: CGRect = .zero
    @Published var hiddenTraySlot: Int? = nil
    @Published var ghostCells: [GridPos: BlockColor] = [:]
    @Published var willClearCells: Set<GridPos> = []
    @Published var clearingTiles: [GridPos: BlockColor] = [:]
    @Published var floatBanner: String? = nil
    @Published var boardShakeTrigger: CGFloat = 0
    @Published var trayGeneration: Int = 0

    let dragController = DragOverlayController()
    let effectsController = EffectsController()

    private var traySlotFrames: [Int: CGRect] = [:]
    private var snapPos: GridPos? = nil
    private var lastDragCenterGlobal: CGPoint = .zero
    private var movesWithoutClear: Int = 0
    private var hasCelebratedBest: Bool = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    var cellSize: CGFloat {
        guard boardFrame.width > 0 else { return 38 }
        return (boardFrame.width + Self.boardGap) / CGFloat(Self.gridSize) - Self.boardGap
    }

    init() {
        loadOrNewGame()
        lightHaptic.prepare()
        mediumHaptic.prepare()
    }

    func updateBoardFrame(_ frame: CGRect) {
        if frame.width > 0, boardFrame != frame {
            boardFrame = frame
        }
    }

    func updateTraySlotFrame(slot: Int, frame: CGRect) {
        if frame.width > 0 {
            traySlotFrames[slot] = frame
        }
    }

    func toggleSound() {
        soundOn.toggle()
        UserDefaults.standard.set(soundOn, forKey: "bb_sound")
        if soundOn { SoundEngine.shared.buttonTap() }
    }

    func startNewGame(userInitiated: Bool = false) {
        board = Array(repeating: Array(repeating: nil, count: Self.gridSize), count: Self.gridSize)
        score = 0
        combo = 0
        movesWithoutClear = 0
        hasCelebratedBest = false
        isGameOver = false
        hiddenTraySlot = nil
        snapPos = nil
        dragController.clearImmediately()
        effectsController.clearAll()
        clearingTiles.removeAll()
        ghostCells.removeAll()
        willClearCells.removeAll()
        spawnTray()
        saveState()

        if userInitiated && soundOn {
            SoundEngine.shared.buttonTap()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                SoundEngine.shared.traySpawn()
            }
        }
    }

    private func randomPiece() -> BlockPiece {
        BlockPiece(shape: shapes.randomElement() ?? [[1]], color: BlockColor.allCases.randomElement() ?? .blue)
    }

    private func spawnTray() {
        defer { trayGeneration += 1 }
        for _ in 0..<15 {
            let candidate = [randomPiece(), randomPiece(), randomPiece()]
            if candidate.contains(where: { canPlaceAnywhere($0.shape) }) {
                tray = candidate
                return
            }
        }
        tray = [randomPiece(), randomPiece(), randomPiece()]
    }

    func canPlace(_ shape: [[Int]], row startR: Int, col startC: Int) -> Bool {
        let rows = shape.count, cols = shape[0].count
        if startR < 0 || startC < 0 || startR + rows > Self.gridSize || startC + cols > Self.gridSize { return false }
        for r in 0..<rows {
            for c in 0..<cols where shape[r][c] == 1 && board[startR + r][startC + c] != nil {
                return false
            }
        }
        return true
    }

    private func canPlaceAnywhere(_ shape: [[Int]]) -> Bool {
        let rows = shape.count, cols = shape[0].count
        for r in 0...(Self.gridSize - rows) {
            for c in 0...(Self.gridSize - cols) {
                if canPlace(shape, row: r, col: c) { return true }
            }
        }
        return false
    }

    private func checkGameOver() -> Bool {
        tray.allSatisfy { piece in
            guard let piece else { return true }
            return !canPlaceAnywhere(piece.shape)
        }
    }

    private func potentialClears(shape: [[Int]], startR: Int, startC: Int) -> (rows: [Int], cols: [Int]) {
        let rows = shape.count, cols = shape[0].count
        func filled(_ r: Int, _ c: Int) -> Bool {
            if board[r][c] != nil { return true }
            let lr = r - startR, lc = c - startC
            return lr >= 0 && lr < rows && lc >= 0 && lc < cols && shape[lr][lc] == 1
        }
        let fullRows = (0..<Self.gridSize).filter { r in (0..<Self.gridSize).allSatisfy { filled(r, $0) } }
        let fullCols = (0..<Self.gridSize).filter { c in (0..<Self.gridSize).allSatisfy { filled($0, c) } }
        return (fullRows, fullCols)
    }

    private func miniScale(for piece: BlockPiece) -> CGFloat {
        let miniSize: CGFloat = max(piece.rows, piece.cols) >= 4 ? 13 : 16
        let miniStep = miniSize + 2
        let fullStep = cellSize + Self.boardGap
        return fullStep > 0 ? miniStep / fullStep : 0.4
    }

    func handleDragChanged(slot: Int, globalLocation: CGPoint, rootFrame: CGRect) {
        guard let piece = tray[slot], boardFrame.width > 0 else { return }

        let fingerLocal = CGPoint(x: globalLocation.x - rootFrame.minX, y: globalLocation.y - rootFrame.minY)

        if dragController.activeSlot != slot {
            hiddenTraySlot = slot
            snapPos = nil
            dragController.beginDrag(
                slot: slot,
                piece: piece,
                fingerLocal: fingerLocal,
                miniScale: miniScale(for: piece)
            )
            lightHaptic.impactOccurred()
            lightHaptic.prepare()
            if soundOn { SoundEngine.shared.pickup() }
        } else {
            dragController.updateFinger(local: fingerLocal)
        }

        let cellStep = (boardFrame.width + Self.boardGap) / CGFloat(Self.gridSize)
        let pieceW = CGFloat(piece.cols) * cellStep - Self.boardGap
        let pieceH = CGFloat(piece.rows) * cellStep - Self.boardGap
        let centerGlobal = CGPoint(x: globalLocation.x, y: globalLocation.y - Self.fingerOffsetY)
        lastDragCenterGlobal = centerGlobal

        let left = centerGlobal.x - pieceW / 2
        let top = centerGlobal.y - pieceH / 2
        let col = Int(round((left - boardFrame.minX) / cellStep))
        let row = Int(round((top - boardFrame.minY) / cellStep))
        let pos = GridPos(r: row, c: col)

        if pos == snapPos { return }
        snapPos = pos

        if canPlace(piece.shape, row: row, col: col) {
            var ghosts: [GridPos: BlockColor] = [:]
            for r in 0..<piece.rows {
                for c in 0..<piece.cols where piece.shape[r][c] == 1 {
                    ghosts[GridPos(r: row + r, c: col + c)] = piece.color
                }
            }
            ghostCells = ghosts

            let clears = potentialClears(shape: piece.shape, startR: row, startC: col)
            var highlight = Set<GridPos>()
            for r in clears.rows { for c in 0..<Self.gridSize { highlight.insert(GridPos(r: r, c: c)) } }
            for c in clears.cols { for r in 0..<Self.gridSize { highlight.insert(GridPos(r: r, c: c)) } }
            willClearCells = highlight
        } else {
            if !ghostCells.isEmpty { ghostCells = [:] }
            if !willClearCells.isEmpty { willClearCells = [] }
        }
    }

    func handleDragEnded(rootFrame: CGRect) {
        guard let slot = dragController.activeSlot,
              let piece = tray[slot] else {
            dragController.clearImmediately()
            hiddenTraySlot = nil
            snapPos = nil
            ghostCells = [:]
            willClearCells = []
            return
        }

        let currentSnap = snapPos
        let wasOnBoard = boardFrame.insetBy(dx: -16, dy: -16).contains(lastDragCenterGlobal)

        snapPos = nil
        ghostCells = [:]
        willClearCells = []

        if let pos = currentSnap, canPlace(piece.shape, row: pos.r, col: pos.c) {
            dragController.clearImmediately()
            hiddenTraySlot = nil
            placePiece(slot: slot, piece: piece, startR: pos.r, startC: pos.c)
        } else {
            if wasOnBoard && soundOn {
                SoundEngine.shared.invalidDrop()
            }
            if let slotFrame = traySlotFrames[slot] {
                let targetLocal = CGPoint(x: slotFrame.midX - rootFrame.minX, y: slotFrame.midY - rootFrame.minY)
                dragController.snapBack(to: targetLocal, miniScale: miniScale(for: piece)) { [weak self] in
                    if self?.hiddenTraySlot == slot {
                        self?.hiddenTraySlot = nil
                    }
                }
            } else {
                dragController.clearImmediately()
                hiddenTraySlot = nil
            }
        }
    }

    private func placePiece(slot: Int, piece: BlockPiece, startR: Int, startC: Int) {
        var placedCount = 0
        for r in 0..<piece.rows {
            for c in 0..<piece.cols where piece.shape[r][c] == 1 {
                board[startR + r][startC + c] = piece.color
                placedCount += 1
            }
        }
        tray[slot] = nil
        score += placedCount

        let fullRows = (0..<Self.gridSize).filter { r in board[r].allSatisfy { $0 != nil } }
        let fullCols = (0..<Self.gridSize).filter { c in (0..<Self.gridSize).allSatisfy { board[$0][c] != nil } }
        let totalLines = fullRows.count + fullCols.count

        if totalLines > 0 {
            combo += 1
            movesWithoutClear = 0
            let bonus = totalLines * 10 * combo + (totalLines >= 2 ? totalLines * 5 : 0)
            score += bonus

            var toClear = Set<GridPos>()
            for r in fullRows { for c in 0..<Self.gridSize { toClear.insert(GridPos(r: r, c: c)) } }
            for c in fullCols { for r in 0..<Self.gridSize { toClear.insert(GridPos(r: r, c: c)) } }

            let cellStep = (boardFrame.width + Self.boardGap) / CGFloat(Self.gridSize)
            let cellSize = cellStep - Self.boardGap

            for r in fullRows {
                effectsController.addLineFlash(LineFlash(isRow: true, index: r, alpha: 1.0, thicknessScale: 1.15, color: piece.color.flatColor))
            }
            for c in fullCols {
                effectsController.addLineFlash(LineFlash(isRow: false, index: c, alpha: 1.0, thicknessScale: 1.15, color: piece.color.flatColor))
            }

            var poppedColors: [GridPos: BlockColor] = [:]
            var sumX: CGFloat = 0
            var sumY: CGFloat = 0
            for p in toClear {
                let cx = boardFrame.minX + CGFloat(p.c) * cellStep + cellSize / 2
                let cy = boardFrame.minY + CGFloat(p.r) * cellStep + cellSize / 2
                sumX += cx
                sumY += cy
                if let col = board[p.r][p.c] {
                    poppedColors[p] = col
                    effectsController.spawnBurst(at: CGPoint(x: cx, y: cy), color: col.flatColor, count: totalLines >= 2 ? 8 : 6)
                }
                board[p.r][p.c] = nil
            }

            if !toClear.isEmpty {
                let avgX = sumX / CGFloat(toClear.count)
                let avgY = sumY / CGFloat(toClear.count)
                let popupColor = combo >= 2 ? Color(hex: 0x4EF2FF) : Color(hex: 0xFFE047)
                effectsController.addFloatingPopup(
                    FloatingPopup(text: "+\(placedCount + bonus)", x: avgX, y: avgY, alpha: 1.0, scale: 0.85, color: popupColor)
                )
            }

            clearingTiles = poppedColors
            notifyHaptic.notificationOccurred(.success)
            notifyHaptic.prepare()
            if soundOn { SoundEngine.shared.clear(level: combo + totalLines - 1) }
            if totalLines >= 2 || combo >= 2 { triggerBoardShake() }

            if combo >= 2 {
                showBanner("COMBO x\(combo)! +\(bonus)")
            } else if totalLines >= 2 {
                showBanner(totalLines >= 3 ? "TUYỆT ĐỈNH! ✨" : "XUẤT SẮC! ✨")
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                self?.clearingTiles.removeAll()
            }
        } else {
            mediumHaptic.impactOccurred()
            mediumHaptic.prepare()
            if soundOn { SoundEngine.shared.place() }
            movesWithoutClear += 1
            if movesWithoutClear >= 3 { combo = 0 }
        }

        let previousBest = bestScore
        if score > bestScore {
            bestScore = score
            UserDefaults.standard.set(bestScore, forKey: "bb_best")
            if previousBest > 0 && !hasCelebratedBest {
                hasCelebratedBest = true
                effectsController.spawnCelebrationSparkles(in: boardFrame)
                if soundOn {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        SoundEngine.shared.newRecord()
                    }
                }
                if floatBanner == nil { showBanner("KỶ LỤC MỚI! 👑") }
            }
        }

        if tray.allSatisfy({ $0 == nil }) {
            spawnTray()
            if soundOn {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    SoundEngine.shared.traySpawn()
                }
            }
        }
        saveState()

        if checkGameOver() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                if self.soundOn { SoundEngine.shared.gameOver() }
                self.isGameOver = true
            }
        }
    }

    private func triggerBoardShake() {
        withAnimation(.linear(duration: 0.24)) {
            boardShakeTrigger += 1
        }
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
            floatBanner = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in
            if self?.floatBanner == text {
                withAnimation(.easeOut(duration: 0.2)) {
                    self?.floatBanner = nil
                }
            }
        }
    }

    private func saveState() {
        let rawBoard = board.map { row in row.map { $0?.rawValue } }
        let state = SavedState(board: rawBoard, tray: tray, score: score, combo: combo, movesWithoutClear: movesWithoutClear)
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: "bb_state")
        }
    }

    private func loadOrNewGame() {
        if let data = UserDefaults.standard.data(forKey: "bb_state"),
           let state = try? JSONDecoder().decode(SavedState.self, from: data),
           state.board.count == Self.gridSize {
            board = state.board.map { row in row.map { $0.flatMap(BlockColor.init(rawValue:)) } }
            tray = state.tray
            score = state.score
            combo = state.combo
            movesWithoutClear = state.movesWithoutClear
            if checkGameOver() { isGameOver = true }
            return
        }
        startNewGame()
    }
}

// MARK: - Helpers & Geometry Effects

struct BoardFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    var amplitude: CGFloat = 6

    func effectValue(size: CGSize) -> ProjectionTransform {
        let progress = animatableData.truncatingRemainder(dividingBy: 1)
        let decay = 1.0 - progress
        let translation = sin(progress * .pi * 6) * amplitude * decay
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

// MARK: - Lightweight Starfield Background (No dynamic blur shadows)

struct StarSpec {
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    let duration: Double
    let delay: Double
    let color: Color
}

struct StarfieldBackgroundView: View {
    @State private var twinkle = false

    private let stars: [StarSpec] = [
        StarSpec(x: 0.08, y: 0.07, size: 3.0, duration: 1.9, delay: 0.0, color: .white),
        StarSpec(x: 0.22, y: 0.14, size: 2.2, duration: 2.4, delay: 0.5, color: Color(hex: 0x4EF2FF)),
        StarSpec(x: 0.42, y: 0.05, size: 2.8, duration: 2.1, delay: 0.2, color: Color(hex: 0xFFE047)),
        StarSpec(x: 0.68, y: 0.09, size: 2.0, duration: 2.7, delay: 0.8, color: .white),
        StarSpec(x: 0.89, y: 0.06, size: 3.2, duration: 1.8, delay: 0.3, color: Color(hex: 0x4EF2FF)),
        StarSpec(x: 0.93, y: 0.22, size: 2.4, duration: 2.3, delay: 1.1, color: .white),
        StarSpec(x: 0.05, y: 0.28, size: 2.6, duration: 2.5, delay: 0.4, color: Color(hex: 0xFFE047)),
        StarSpec(x: 0.14, y: 0.48, size: 2.0, duration: 2.8, delay: 0.9, color: .white),
        StarSpec(x: 0.91, y: 0.52, size: 2.8, duration: 2.0, delay: 0.6, color: Color(hex: 0x4EF2FF)),
        StarSpec(x: 0.07, y: 0.72, size: 3.0, duration: 2.2, delay: 1.2, color: Color(hex: 0xC06CFF)),
        StarSpec(x: 0.85, y: 0.74, size: 2.5, duration: 2.6, delay: 0.1, color: Color(hex: 0xFFE047)),
        StarSpec(x: 0.24, y: 0.88, size: 2.2, duration: 2.1, delay: 0.7, color: .white),
        StarSpec(x: 0.52, y: 0.93, size: 2.8, duration: 2.4, delay: 0.3, color: Color(hex: 0x4EF2FF)),
        StarSpec(x: 0.78, y: 0.90, size: 2.4, duration: 1.9, delay: 1.0, color: .white),
        StarSpec(x: 0.35, y: 0.20, size: 1.8, duration: 2.9, delay: 0.4, color: .white),
        StarSpec(x: 0.74, y: 0.18, size: 2.2, duration: 2.2, delay: 0.7, color: Color(hex: 0xFFE047))
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x1F366E), Color(hex: 0x122249), Color(hex: 0x0A1328)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [Color(hex: 0x32D7FF).opacity(0.14), .clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 340
                )

                ForEach(0..<stars.count, id: \.self) { i in
                    let s = stars[i]
                    ZStack {
                        Circle()
                            .fill(s.color.opacity(0.26))
                            .frame(width: s.size * 2.6, height: s.size * 2.6)
                        Circle()
                            .fill(s.color)
                            .frame(width: s.size, height: s.size)
                    }
                    .opacity(twinkle ? 0.90 : 0.20)
                    .scaleEffect(twinkle ? 1.22 : 0.78)
                    .position(x: geo.size.width * s.x, y: geo.size.height * s.y)
                    .animation(
                        .easeInOut(duration: s.duration)
                            .repeatForever(autoreverses: true)
                            .delay(s.delay),
                        value: twinkle
                    )
                }
            }
            .onAppear { twinkle = true }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Zero-GeometryReader BlockTileView

struct BlockTileView: View {
    let color: BlockColor
    var cornerRadius: CGFloat = 6
    var isGhost: Bool = false
    var isHighlighted: Bool = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(color.gradient)
            .overlay(
                RoundedRectangle(cornerRadius: max(2, cornerRadius - 2), style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(isHighlighted ? 0.62 : 0.42), location: 0.0),
                                .init(color: .white.opacity(0.0), location: 0.44),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .padding(2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(isHighlighted ? 0.95 : 0.55), .black.opacity(0.32)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isHighlighted ? 2.4 : 1.5
                    )
            )
            .overlay(
                isHighlighted ?
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color(hex: 0x4EF2FF).opacity(0.85), lineWidth: 1.5)
                        .shadow(color: Color(hex: 0x4EF2FF).opacity(0.8), radius: 6)
                    : nil
            )
            .opacity(isGhost ? 0.44 : 1.0)
            .scaleEffect(isGhost ? 0.94 : (isHighlighted ? 1.03 : 1.0))
    }
}

struct ClearingTileView: View {
    let color: BlockColor
    @State private var animateOut = false

    var body: some View {
        BlockTileView(color: color, cornerRadius: 6, isHighlighted: true)
            .scaleEffect(animateOut ? 0.15 : 1.06)
            .opacity(animateOut ? 0.0 : 1.0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.20)) {
                    animateOut = true
                }
            }
    }
}

// MARK: - Isolated Floating Piece Overlay (Updates at 60-120fps without touching Board)

struct FloatingPieceOverlay: View {
    @ObservedObject var drag: DragOverlayController
    let cellSize: CGFloat

    private let shadowPad: CGFloat = 24

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let piece = drag.piece {
                let gap = GameViewModel.boardGap
                let pieceW = CGFloat(piece.cols) * (cellSize + gap) - gap
                let pieceH = CGFloat(piece.rows) * (cellSize + gap) - gap
                let halfW = pieceW / 2 + shadowPad
                let halfH = pieceH / 2 + shadowPad

                VStack(spacing: gap) {
                    ForEach(0..<piece.rows, id: \.self) { r in
                        HStack(spacing: gap) {
                            ForEach(0..<piece.cols, id: \.self) { c in
                                if piece.shape[r][c] == 1 {
                                    BlockTileView(color: piece.color, cornerRadius: 6)
                                        .frame(width: cellSize, height: cellSize)
                                } else {
                                    Color.clear.frame(width: cellSize, height: cellSize)
                                }
                            }
                        }
                    }
                }
                .padding(shadowPad)
                .shadow(color: piece.color.flatColor.opacity(0.40), radius: 10, y: 4)
                .shadow(color: .black.opacity(0.40), radius: 8, y: 7)
                .drawingGroup()
                .scaleEffect(drag.pickupScale)
                .offset(y: -drag.liftOffset)
                .offset(x: drag.fingerLocal.x - halfW, y: drag.fingerLocal.y - halfH)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

// MARK: - Isolated Effects Overlay (Updates at 60-120fps via CADisplayLink)

struct EffectsOverlayView: View {
    @ObservedObject var effects: EffectsController
    let boardFrame: CGRect
    let rootFrame: CGRect

    var body: some View {
        ZStack {
            Canvas { context, _ in
                let step = (boardFrame.width + GameViewModel.boardGap) / CGFloat(GameViewModel.gridSize)
                let cell = step - GameViewModel.boardGap

                for flash in effects.lineFlashes where boardFrame.width > 0 {
                    let rect: CGRect
                    if flash.isRow {
                        let cy = boardFrame.minY - rootFrame.minY + CGFloat(flash.index) * step + cell / 2
                        let h = max(4, cell * flash.thicknessScale)
                        rect = CGRect(x: boardFrame.minX - rootFrame.minX, y: cy - h / 2, width: boardFrame.width, height: h)
                    } else {
                        let cx = boardFrame.minX - rootFrame.minX + CGFloat(flash.index) * step + cell / 2
                        let w = max(4, cell * flash.thicknessScale)
                        rect = CGRect(x: cx - w / 2, y: boardFrame.minY - rootFrame.minY, width: w, height: boardFrame.height)
                    }
                    let path = Path(roundedRect: rect, cornerRadius: 8)
                    context.opacity = flash.alpha * 0.55
                    context.fill(path, with: .color(flash.color))

                    let coreRect = rect.insetBy(
                        dx: flash.isRow ? 0 : rect.width * 0.28,
                        dy: flash.isRow ? rect.height * 0.28 : 0
                    )
                    context.opacity = flash.alpha * 0.92
                    context.fill(Path(roundedRect: coreRect, cornerRadius: 6), with: .color(.white))
                }

                for p in effects.particles {
                    let px = p.x - rootFrame.minX
                    let py = p.y - rootFrame.minY
                    var ctx = context
                    ctx.translateBy(x: px, y: py)
                    ctx.rotate(by: Angle(radians: p.rotation))

                    ctx.opacity = p.alpha * 0.28
                    let glowRect = CGRect(x: -p.size * 1.1, y: -p.size * 1.1, width: p.size * 2.2, height: p.size * 2.2)
                    ctx.fill(Path(ellipseIn: glowRect), with: .color(p.color))

                    ctx.opacity = p.alpha
                    switch p.kind {
                    case .sparkle:
                        ctx.fill(sparklePath(radius: p.size * 0.95), with: .color(p.color))
                        ctx.fill(sparklePath(radius: p.size * 0.52), with: .color(.white))
                    case .circle:
                        let r = CGRect(x: -p.size * 0.5, y: -p.size * 0.5, width: p.size, height: p.size)
                        ctx.fill(Path(ellipseIn: r), with: .color(p.color))
                    case .square:
                        let r = CGRect(x: -p.size * 0.5, y: -p.size * 0.5, width: p.size, height: p.size)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(p.color))
                    }
                }
            }

            ForEach(effects.floatingPopups) { pop in
                Text(pop.text)
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [.white, pop.color], startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: pop.color.opacity(0.85), radius: 8)
                    .shadow(color: .black.opacity(0.75), radius: 3, y: 2)
                    .scaleEffect(pop.scale)
                    .opacity(pop.alpha)
                    .position(x: pop.x - rootFrame.minX, y: pop.y - rootFrame.minY)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func sparklePath(radius: CGFloat) -> Path {
        var path = Path()
        let inner = radius * 0.28
        for i in 0..<8 {
            let angle = Double(i) * (.pi / 4.0)
            let r = (i % 2 == 0) ? radius : inner
            let pt = CGPoint(x: cos(angle) * Double(r), y: sin(angle) * Double(r))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Main GameView

struct GameView: View {
    @StateObject private var vm = GameViewModel()

    var body: some View {
        GeometryReader { rootGeo in
            let rootFrame = rootGeo.frame(in: .global)
            ZStack {
                StarfieldBackgroundView()

                VStack(spacing: 12) {
                    headerView

                    scoreView

                    boardView

                    Spacer(minLength: 4)

                    HStack(spacing: 10) {
                        ForEach(0..<3, id: \.self) { slot in
                            traySlotView(slot: slot, rootFrame: rootFrame)
                        }
                    }
                    .frame(height: 112)
                    .padding(.bottom, 8)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 440)

                FloatingPieceOverlay(drag: vm.dragController, cellSize: vm.cellSize)

                EffectsOverlayView(
                    effects: vm.effectsController,
                    boardFrame: vm.boardFrame,
                    rootFrame: rootFrame
                )

                if let banner = vm.floatBanner {
                    Text(banner)
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color(hex: 0xFFE047), Color(hex: 0xFFA033)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: Color(hex: 0xFFE047).opacity(0.85), radius: 14)
                        .shadow(color: .black.opacity(0.75), radius: 6, y: 4)
                        .transition(.scale(scale: 0.55).combined(with: .opacity))
                        .allowsHitTesting(false)
                }

                if vm.isGameOver { gameOverOverlay }
            }
        }
    }

    private var headerView: some View {
        HStack {
            HStack(spacing: 6) {
                Text("👑")
                Text("\(vm.bestScore)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(Color(hex: 0xFFD54F))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.11))
            .overlay(Capsule().stroke(Color(hex: 0xFFD54F).opacity(0.28), lineWidth: 1))
            .clipShape(Capsule())

            Spacer()

            HStack(spacing: 10) {
                Button(action: { vm.toggleSound() }) {
                    Image(systemName: vm.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Button(action: { vm.startNewGame(userInitiated: true) }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(.top, 6)
    }

    private var scoreView: some View {
        VStack(spacing: 4) {
            Text("\(vm.score)")
                .font(.system(size: 48, weight: .black, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [.white, Color(hex: 0xCFE8FF)], startPoint: .top, endPoint: .bottom)
                )
                .shadow(color: Color(hex: 0x4EF2FF).opacity(0.28), radius: 10, y: 2)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

            Text(vm.combo >= 2 ? "🔥 COMBO x\(vm.combo)" : " ")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundColor(Color(hex: 0x4EF2FF))
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(vm.combo >= 2 ? Color(hex: 0x4EF2FF).opacity(0.16) : Color.clear)
                .clipShape(Capsule())
                .shadow(color: Color(hex: 0x4EF2FF).opacity(vm.combo >= 2 ? 0.6 : 0), radius: 8)
                .opacity(vm.combo >= 2 ? 1 : 0)
        }
    }

    private var boardView: some View {
        VStack(spacing: GameViewModel.boardGap) {
            ForEach(0..<GameViewModel.gridSize, id: \.self) { r in
                HStack(spacing: GameViewModel.boardGap) {
                    ForEach(0..<GameViewModel.gridSize, id: \.self) { c in
                        boardCellView(r: r, c: c)
                    }
                }
            }
        }
        .background(GeometryReader { geo in
            let frame = geo.frame(in: .global)
            Color.clear
                .onAppear {
                    DispatchQueue.main.async { vm.updateBoardFrame(frame) }
                }
                .preference(key: BoardFrameKey.self, value: frame)
        })
        .onPreferenceChange(BoardFrameKey.self) { newFrame in
            vm.updateBoardFrame(newFrame)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(10)
        .background(Color(hex: 0x0B1326))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color(hex: 0x4EF2FF).opacity(0.26), .white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
        )
        .shadow(color: Color(hex: 0x32D7FF).opacity(0.12), radius: 18)
        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
        .modifier(ShakeEffect(animatableData: vm.boardShakeTrigger))
    }

    @ViewBuilder
    private func boardCellView(r: Int, c: Int) -> some View {
        let pos = GridPos(r: r, c: c)
        let isHighlighted = vm.willClearCells.contains(pos)
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(hex: 0x172546))

            if let color = vm.board[r][c] {
                BlockTileView(color: color, cornerRadius: 6, isHighlighted: isHighlighted)
            } else if let ghostColor = vm.ghostCells[pos] {
                BlockTileView(color: ghostColor, cornerRadius: 6, isGhost: true, isHighlighted: isHighlighted)
            } else if let clearedColor = vm.clearingTiles[pos] {
                ClearingTileView(color: clearedColor)
            }
        }
    }

    @ViewBuilder
    private func traySlotView(slot: Int, rootFrame: CGRect) -> some View {
        let piece = vm.tray[slot]
        let isHidden = vm.hiddenTraySlot == slot
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            if let piece, !isHidden {
                let miniSize: CGFloat = max(piece.rows, piece.cols) >= 4 ? 13 : 16
                VStack(spacing: 2) {
                    ForEach(0..<piece.rows, id: \.self) { r in
                        HStack(spacing: 2) {
                            ForEach(0..<piece.cols, id: \.self) { c in
                                if piece.shape[r][c] == 1 {
                                    BlockTileView(color: piece.color, cornerRadius: 3)
                                        .frame(width: miniSize, height: miniSize)
                                } else {
                                    Color.clear.frame(width: miniSize, height: miniSize)
                                }
                            }
                        }
                    }
                }
                .id("\(slot)-\(vm.trayGeneration)")
                .transition(.scale(scale: 0.45).combined(with: .opacity))
            }
        }
        .background(
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                Color.clear
                    .onAppear { vm.updateTraySlotFrame(slot: slot, frame: frame) }
                    .onChange(of: frame) { newFrame in
                        vm.updateTraySlotFrame(slot: slot, frame: newFrame)
                    }
            }
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.68), value: vm.trayGeneration)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    vm.handleDragChanged(slot: slot, globalLocation: value.location, rootFrame: rootFrame)
                }
                .onEnded { _ in
                    vm.handleDragEnded(rootFrame: rootFrame)
                }
        )
    }

    private var gameOverOverlay: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("HẾT LƯỢT!")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(Color(hex: 0xFF6B78))
                VStack(spacing: 4) {
                    Text("ĐIỂM CỦA BẠN").font(.system(size: 12, weight: .bold)).foregroundColor(.white.opacity(0.7))
                    Text("\(vm.score)").font(.system(size: 46, weight: .black, design: .rounded)).foregroundColor(.white)
                }
                Text("👑 Kỷ lục: \(vm.bestScore)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(Color(hex: 0xFFD54F))
                Button(action: { vm.startNewGame(userInitiated: true) }) {
                    Text("CHƠI LẠI")
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(LinearGradient(colors: [Color(hex: 0x4CD964), Color(hex: 0x21A638)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: Color(hex: 0x157526), radius: 0, y: 5)
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 310)
            .background(LinearGradient(colors: [Color(hex: 0x21376B), Color(hex: 0x142246)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 2))
            .shadow(color: .black.opacity(0.6), radius: 24)
        }
    }
}