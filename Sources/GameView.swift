import SwiftUI
import AVFoundation
import UIKit
import QuartzCore

// MARK: - Models

enum BlockColor: Int, CaseIterable, Codable {
    case red = 0, orange, yellow, green, cyan, blue, purple

    var gradientColors: (UIColor, UIColor) {
        switch self {
        case .red:    return (UIColor(hex: 0xFF5E6C), UIColor(hex: 0xD92638))
        case .orange: return (UIColor(hex: 0xFFA033), UIColor(hex: 0xE66A00))
        case .yellow: return (UIColor(hex: 0xFFE047), UIColor(hex: 0xE0A800))
        case .green:  return (UIColor(hex: 0x4CD964), UIColor(hex: 0x1E9E35))
        case .cyan:   return (UIColor(hex: 0x32D7FF), UIColor(hex: 0x0095CC))
        case .blue:   return (UIColor(hex: 0x4B8BFF), UIColor(hex: 0x1C54D4))
        case .purple: return (UIColor(hex: 0xC06CFF), UIColor(hex: 0x8429D6))
        }
    }

    var uiFlatColor: UIColor {
        switch self {
        case .red:    return UIColor(hex: 0xFF5E6C)
        case .orange: return UIColor(hex: 0xFFA033)
        case .yellow: return UIColor(hex: 0xFFE047)
        case .green:  return UIColor(hex: 0x4CD964)
        case .cyan:   return UIColor(hex: 0x32D7FF)
        case .blue:   return UIColor(hex: 0x4B8BFF)
        case .purple: return UIColor(hex: 0xC06CFF)
        }
    }

    var flatColor: Color {
        Color(uiFlatColor)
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

enum ParticleKind: Hashable {
    case circle
    case sparkle
    case square
}

struct SavedState: Codable {
    let board: [[Int?]]
    let tray: [BlockPiece?]
    let score: Int
    let combo: Int
    let movesWithoutClear: Int
}

enum BoardCellRenderState: Equatable {
    case empty
    case filled(BlockColor, highlighted: Bool)
    case ghost(BlockColor, highlighted: Bool)
}

// MARK: - Color Helpers

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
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

// MARK: - Pre-baked Zero-Allocation SoundEngine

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

        var poolSize: Int {
            switch self {
            case .pickup, .place, .clear: return 3
            case .invalidDrop, .buttonTap: return 2
            case .traySpawn, .newRecord, .gameOver: return 1
            }
        }
    }

    private var playerPools: [SoundKey: [AVAudioPlayer]] = [:]
    private var poolCursor: [SoundKey: Int] = [:]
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
        play(.clear(min(max(level, 1), 8)))
    }

    private func play(_ key: SoundKey) {
        guard let pool = playerPools[key], !pool.isEmpty else { return }
        if let idle = pool.first(where: { !$0.isPlaying }) {
            idle.currentTime = 0
            idle.play()
            return
        }
        let idx = (poolCursor[key] ?? 0) % pool.count
        poolCursor[key] = idx + 1
        let player = pool[idx]
        player.currentTime = 0
        player.play()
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

            var builtPools: [SoundKey: [AVAudioPlayer]] = [:]
            for (key, data) in encoded {
                var pool: [AVAudioPlayer] = []
                pool.reserveCapacity(key.poolSize)
                for _ in 0..<key.poolSize {
                    if let player = try? AVAudioPlayer(data: data) {
                        player.prepareToPlay()
                        pool.append(player)
                    }
                }
                builtPools[key] = pool
            }

            DispatchQueue.main.async { [weak self] in
                self?.playerPools = builtPools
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

// MARK: - Pre-baked GPU Bitmap Sprite Cache

@MainActor
final class TileSpriteCache {
    static let shared = TileSpriteCache()

    static let highlightGlowPadding: CGFloat = 8

    private struct TileKey: Hashable {
        let color: BlockColor
        let quantizedSize: Int
        let cornerRadiusX2: Int
        let isGhost: Bool
        let isHighlighted: Bool
    }

    private struct ParticleKey: Hashable {
        let kind: ParticleKind
        let rgbaKey: UInt64
    }

    private var tileCache: [TileKey: UIImage] = [:]
    private var particleCache: [ParticleKey: UIImage] = [:]
    private let screenScale: CGFloat

    private init() {
        screenScale = UIScreen.main.scale
    }

    func warmUpBoardSprites(cellSize: CGFloat) {
        guard cellSize > 4 else { return }
        for color in BlockColor.allCases {
            _ = boardNormal(color, cellSize: cellSize)
            _ = boardGhost(color, cellSize: cellSize)
            _ = boardHighlighted(color, cellSize: cellSize)
            _ = boardGhostHighlighted(color, cellSize: cellSize)
        }
    }

    func boardNormal(_ color: BlockColor, cellSize: CGFloat) -> UIImage {
        tileImage(color: color, size: cellSize, cornerRadius: 6, isGhost: false, isHighlighted: false)
    }

    func boardGhost(_ color: BlockColor, cellSize: CGFloat) -> UIImage {
        tileImage(color: color, size: cellSize, cornerRadius: 6, isGhost: true, isHighlighted: false)
    }

    func boardHighlighted(_ color: BlockColor, cellSize: CGFloat) -> UIImage {
        tileImage(color: color, size: cellSize, cornerRadius: 6, isGhost: false, isHighlighted: true)
    }

    func boardGhostHighlighted(_ color: BlockColor, cellSize: CGFloat) -> UIImage {
        tileImage(color: color, size: cellSize, cornerRadius: 6, isGhost: true, isHighlighted: true)
    }

    func miniTile(_ color: BlockColor, size: CGFloat) -> UIImage {
        tileImage(color: color, size: size, cornerRadius: 3, isGhost: false, isHighlighted: false)
    }

    private func tileImage(
        color: BlockColor,
        size: CGFloat,
        cornerRadius: CGFloat,
        isGhost: Bool,
        isHighlighted: Bool
    ) -> UIImage {
        let qSize = max(1, Int((size * 2).rounded()))
        let key = TileKey(
            color: color,
            quantizedSize: qSize,
            cornerRadiusX2: Int((cornerRadius * 2).rounded()),
            isGhost: isGhost,
            isHighlighted: isHighlighted
        )
        if let cached = tileCache[key] { return cached }

        let drawSize = CGFloat(qSize) / 2.0
        let pad: CGFloat = isHighlighted ? Self.highlightGlowPadding : 0
        let canvasSize = CGSize(width: drawSize + pad * 2, height: drawSize + pad * 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = screenScale
        format.opaque = false

        let image = UIGraphicsImageRenderer(size: canvasSize, format: format).image { rendererCtx in
            let ctx = rendererCtx.cgContext
            ctx.saveGState()

            if isGhost {
                ctx.setAlpha(0.44)
                let scale: CGFloat = 0.94
                let inset = drawSize * (1.0 - scale) * 0.5
                ctx.translateBy(x: pad + inset, y: pad + inset)
                ctx.scaleBy(x: scale, y: scale)
            } else {
                ctx.translateBy(x: pad, y: pad)
            }

            let rect = CGRect(x: 0, y: 0, width: drawSize, height: drawSize)
            let outerPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius).cgPath

            if isHighlighted {
                ctx.saveGState()
                ctx.setShadow(
                    offset: .zero,
                    blur: 6,
                    color: UIColor(hex: 0x4EF2FF, alpha: 0.85).cgColor
                )
                ctx.addPath(outerPath)
                ctx.setFillColor(color.uiFlatColor.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }

            // 1. Base diagonal gradient fill
            ctx.saveGState()
            ctx.addPath(outerPath)
            ctx.clip()
            let (topColor, bottomColor) = color.gradientColors
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [topColor.cgColor, bottomColor.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: drawSize, y: drawSize),
                    options: []
                )
            }

            // 2. Top glossy sheen
            let sheenRect = rect.insetBy(dx: 2, dy: 2)
            let sheenRadius = max(2, cornerRadius - 2)
            let sheenPath = UIBezierPath(roundedRect: sheenRect, cornerRadius: sheenRadius).cgPath
            ctx.saveGState()
            ctx.addPath(sheenPath)
            ctx.clip()
            let topAlpha: CGFloat = isHighlighted ? 0.62 : 0.42
            if let sheenGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor.white.withAlphaComponent(topAlpha).cgColor,
                    UIColor.white.withAlphaComponent(0.0).cgColor
                ] as CFArray,
                locations: [0.0, 0.44]
            ) {
                ctx.drawLinearGradient(
                    sheenGrad,
                    start: CGPoint(x: 0, y: sheenRect.minY),
                    end: CGPoint(x: 0, y: sheenRect.maxY),
                    options: []
                )
            }
            ctx.restoreGState()
            ctx.restoreGState()

            // 3. Bevel stroke border
            let strokeWidth: CGFloat = isHighlighted ? 2.4 : 1.5
            let strokeRect = rect.insetBy(dx: strokeWidth * 0.5, dy: strokeWidth * 0.5)
            let strokePath = UIBezierPath(
                roundedRect: strokeRect,
                cornerRadius: max(1, cornerRadius - strokeWidth * 0.5)
            ).cgPath
            ctx.saveGState()
            ctx.addPath(strokePath)
            ctx.setLineWidth(strokeWidth)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            if let borderGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor.white.withAlphaComponent(isHighlighted ? 0.95 : 0.55).cgColor,
                    UIColor.black.withAlphaComponent(0.32).cgColor
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    borderGrad,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: drawSize, y: drawSize),
                    options: []
                )
            }
            ctx.restoreGState()

            // 4. Outer cyan ring when highlighted
            if isHighlighted {
                let cyanRect = rect.insetBy(dx: 0.75, dy: 0.75)
                ctx.addPath(UIBezierPath(roundedRect: cyanRect, cornerRadius: cornerRadius).cgPath)
                ctx.setStrokeColor(UIColor(hex: 0x4EF2FF, alpha: 0.85).cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()
            }

            ctx.restoreGState()
        }

        tileCache[key] = image
        return image
    }

    func composeDraggedPieceImage(piece: BlockPiece, cellSize: CGFloat, gap: CGFloat) -> UIImage {
        let pieceW = CGFloat(piece.cols) * (cellSize + gap) - gap
        let pieceH = CGFloat(piece.rows) * (cellSize + gap) - gap
        let shadowPad: CGFloat = 24
        let format = UIGraphicsImageRendererFormat()
        format.scale = screenScale
        format.opaque = false

        let blocksImg = UIGraphicsImageRenderer(size: CGSize(width: pieceW, height: pieceH), format: format).image { _ in
            let tileImg = boardNormal(piece.color, cellSize: cellSize)
            for r in 0..<piece.rows {
                for c in 0..<piece.cols where piece.shape[r][c] == 1 {
                    let origin = CGPoint(x: CGFloat(c) * (cellSize + gap), y: CGFloat(r) * (cellSize + gap))
                    tileImg.draw(in: CGRect(origin: origin, size: CGSize(width: cellSize, height: cellSize)))
                }
            }
        }

        let canvasSize = CGSize(width: pieceW + shadowPad * 2, height: pieceH + shadowPad * 2)
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { rCtx in
            let ctx = rCtx.cgContext
            let drawRect = CGRect(x: shadowPad, y: shadowPad, width: pieceW, height: pieceH)

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: 4),
                blur: 10,
                color: piece.color.uiFlatColor.withAlphaComponent(0.40).cgColor
            )
            blocksImg.draw(in: drawRect)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: 7),
                blur: 8,
                color: UIColor.black.withAlphaComponent(0.40).cgColor
            )
            blocksImg.draw(in: drawRect)
            ctx.restoreGState()

            blocksImg.draw(in: drawRect)
        }
    }

    func particleSprite(kind: ParticleKind, color: UIColor) -> UIImage {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let rgbaKey = (UInt64(r * 255) << 24) | (UInt64(g * 255) << 16) | (UInt64(b * 255) << 8) | UInt64(a * 255)
        let key = ParticleKey(kind: kind, rgbaKey: rgbaKey)
        if let cached = particleCache[key] { return cached }

        let baseSize: CGFloat = 14
        let canvasSide: CGFloat = 34
        let center = CGPoint(x: canvasSide * 0.5, y: canvasSide * 0.5)

        let format = UIGraphicsImageRendererFormat()
        format.scale = screenScale
        format.opaque = false

        let image = UIGraphicsImageRenderer(size: CGSize(width: canvasSide, height: canvasSide), format: format).image { rCtx in
            let ctx = rCtx.cgContext

            // Soft glow halo baked directly into bitmap
            let haloRect = CGRect(
                x: center.x - baseSize * 1.1,
                y: center.y - baseSize * 1.1,
                width: baseSize * 2.2,
                height: baseSize * 2.2
            )
            ctx.setFillColor(color.withAlphaComponent(0.28).cgColor)
            ctx.fillEllipse(in: haloRect)

            switch kind {
            case .sparkle:
                ctx.addPath(sparkleCGPath(center: center, radius: baseSize * 0.95))
                ctx.setFillColor(color.cgColor)
                ctx.fillPath()

                ctx.addPath(sparkleCGPath(center: center, radius: baseSize * 0.52))
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fillPath()
            case .circle:
                let rect = CGRect(x: center.x - baseSize * 0.5, y: center.y - baseSize * 0.5, width: baseSize, height: baseSize)
                ctx.setFillColor(color.cgColor)
                ctx.fillEllipse(in: rect)
            case .square:
                let rect = CGRect(x: center.x - baseSize * 0.5, y: center.y - baseSize * 0.5, width: baseSize, height: baseSize)
                ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 2.5).cgPath)
                ctx.setFillColor(color.cgColor)
                ctx.fillPath()
            }
        }

        particleCache[key] = image
        return image
    }

    func renderPopupImage(text: String, color: UIColor) -> UIImage {
        let baseFont = UIFont.systemFont(ofSize: 26, weight: .black)
        let font: UIFont
        if let desc = baseFont.fontDescriptor.withDesign(.rounded) {
            font = UIFont(descriptor: desc, size: 26)
        } else {
            font = baseFont
        }

        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: [.font: font])
        let pad: CGFloat = 14
        let canvasSize = CGSize(width: ceil(textSize.width) + pad * 2, height: ceil(textSize.height) + pad * 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = screenScale
        format.opaque = false

        // Step 1: Render text with vertical white -> color gradient
        let textMaskImg = UIGraphicsImageRenderer(size: textSize, format: format).image { rCtx in
            let ctx = rCtx.cgContext
            nsText.draw(at: .zero, withAttributes: [.font: font, .foregroundColor: UIColor.white])
            ctx.setBlendMode(.sourceIn)
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor.white.cgColor, color.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: textSize.height), options: [])
            }
        }

        // Step 2: Bake glow + drop shadow around gradient text
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { rCtx in
            let ctx = rCtx.cgContext
            let drawRect = CGRect(x: pad, y: pad, width: textSize.width, height: textSize.height)

            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 8, color: color.withAlphaComponent(0.85).cgColor)
            textMaskImg.draw(in: drawRect)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 3, color: UIColor.black.withAlphaComponent(0.75).cgColor)
            textMaskImg.draw(in: drawRect)
            ctx.restoreGState()

            textMaskImg.draw(in: drawRect)
        }
    }

    private func sparkleCGPath(center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let inner = radius * 0.28
        for i in 0..<8 {
            let angle = CGFloat(i) * (.pi / 4.0)
            let r = (i % 2 == 0) ? radius : inner
            let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - 60/120fps CoreAnimation + CADisplayLink Stage (Drag + Effects)

private final class StageOverlayUIView: UIView {
    private enum DragMode {
        case idle
        case dragging
        case snappingBack
    }

    private struct ClearingTileAnim {
        let layer: CALayer
        var elapsed: CFTimeInterval
        let duration: CFTimeInterval
    }

    private struct LineFlashAnim {
        let glowLayer: CALayer
        let coreLayer: CALayer
        let isRow: Bool
        let baseLength: CGFloat
        let cellSize: CGFloat
        var alpha: Double
        var thicknessScale: CGFloat
    }

    private struct ParticleAnim {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var scaleFactor: CGFloat
        var alpha: Double
        var rotation: Double
        var vr: Double
    }

    private struct PopupAnim {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        var alpha: Double
        var scale: CGFloat
    }

    private final class DisplayLinkProxy: NSObject {
        weak var owner: StageOverlayUIView?
        @objc func tick(_ link: CADisplayLink) {
            owner?.stepFrame(link)
        }
    }

    private let dragLayer = CALayer()
    private let effectsLayer = CALayer()

    private var displayLink: CADisplayLink?
    private let proxy = DisplayLinkProxy()

    // Drag animation state
    private var dragMode: DragMode = .idle
    private var dragPos: CGPoint = .zero
    private var dragVel: CGPoint = .zero
    private var dragTargetPos: CGPoint = .zero
    private var liftOffset: CGFloat = 0
    private var liftVel: CGFloat = 0
    private var targetLiftOffset: CGFloat = 0
    private var dragScale: CGFloat = 1.0
    private var scaleVel: CGFloat = 0
    private var targetScale: CGFloat = 1.0
    private var snapBackCompletion: (() -> Void)?

    // Active effects & pooled CALayers
    private var clearingTiles: [ClearingTileAnim] = []
    private var lineFlashes: [LineFlashAnim] = []
    private var particles: [ParticleAnim] = []
    private var popups: [PopupAnim] = []
    private var layerPool: [CALayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false

        dragLayer.isHidden = true
        dragLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.addSublayer(dragLayer)
        layer.addSublayer(effectsLayer)

        proxy.owner = self
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        displayLink?.invalidate()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectsLayer.frame = bounds
        CATransaction.commit()
    }

    private func convertGlobalPoint(_ globalPt: CGPoint) -> CGPoint {
        guard let window else { return globalPt }
        return convert(globalPt, from: window)
    }

    private func convertGlobalRect(_ globalRect: CGRect) -> CGRect {
        guard let window else { return globalRect }
        return convert(globalRect, from: window)
    }

    private func acquireLayer() -> CALayer {
        if let recycled = layerPool.popLast() {
            recycled.transform = CATransform3DIdentity
            recycled.opacity = 1
            recycled.cornerRadius = 0
            recycled.backgroundColor = nil
            recycled.contents = nil
            recycled.isHidden = false
            return recycled
        }
        return CALayer()
    }

    private func recycleLayer(_ l: CALayer) {
        l.removeFromSuperlayer()
        if layerPool.count < 160 {
            l.contents = nil
            l.backgroundColor = nil
            l.transform = CATransform3DIdentity
            layerPool.append(l)
        }
    }

    // MARK: Drag Control

    func beginDrag(piece: BlockPiece, globalLocation: CGPoint, cellSize: CGFloat, miniScale: CGFloat) {
        snapBackCompletion = nil
        let local = convertGlobalPoint(globalLocation)
        let img = TileSpriteCache.shared.composeDraggedPieceImage(
            piece: piece,
            cellSize: cellSize,
            gap: GameViewModel.boardGap
        )

        dragMode = .dragging
        dragPos = local
        dragTargetPos = local
        dragVel = .zero
        liftOffset = 0
        liftVel = 0
        targetLiftOffset = GameViewModel.fingerOffsetY
        dragScale = miniScale
        scaleVel = 0
        targetScale = 1.0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dragLayer.contents = img.cgImage
        dragLayer.bounds = CGRect(origin: .zero, size: img.size)
        dragLayer.contentsScale = img.scale
        dragLayer.opacity = 1.0
        dragLayer.isHidden = false
        applyDragTransform()
        CATransaction.commit()

        displayLink?.isPaused = false
    }

    func updateDragFinger(globalLocation: CGPoint) {
        guard dragMode == .dragging else { return }
        let local = convertGlobalPoint(globalLocation)
        dragPos = local
        dragTargetPos = local

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dragLayer.position = CGPoint(x: dragPos.x, y: dragPos.y - liftOffset)
        CATransaction.commit()
    }

    func snapBack(toGlobal: CGPoint, miniScale: CGFloat, onComplete: @escaping () -> Void) {
        dragMode = .snappingBack
        dragTargetPos = convertGlobalPoint(toGlobal)
        targetLiftOffset = 0
        targetScale = miniScale
        snapBackCompletion = onComplete
        displayLink?.isPaused = false
    }

    func clearDragImmediately() {
        snapBackCompletion = nil
        dragMode = .idle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dragLayer.isHidden = true
        dragLayer.contents = nil
        CATransaction.commit()
        pauseIfIdle()
    }

    private func applyDragTransform() {
        dragLayer.position = CGPoint(x: dragPos.x, y: dragPos.y - liftOffset)
        dragLayer.transform = CATransaction.disableTransformScale(dragScale)
    }

    // MARK: Effects Control

    func clearAllEffects() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for item in clearingTiles { recycleLayer(item.layer) }
        for item in lineFlashes {
            recycleLayer(item.glowLayer)
            recycleLayer(item.coreLayer)
        }
        for item in particles { recycleLayer(item.layer) }
        for item in popups { recycleLayer(item.layer) }
        CATransaction.commit()

        clearingTiles.removeAll()
        lineFlashes.removeAll()
        particles.removeAll()
        popups.removeAll()
        pauseIfIdle()
    }

    func spawnClearingTile(globalCenter: CGPoint, color: BlockColor, cellSize: CGFloat) {
        let img = TileSpriteCache.shared.boardHighlighted(color, cellSize: cellSize)
        let localCenter = convertGlobalPoint(globalCenter)
        let l = acquireLayer()
        l.contents = img.cgImage
        l.contentsScale = img.scale
        l.bounds = CGRect(origin: .zero, size: img.size)
        l.position = localCenter
        l.opacity = 1.0
        l.transform = CATransaction.disableTransformScale(1.06)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectsLayer.addSublayer(l)
        CATransaction.commit()

        clearingTiles.append(ClearingTileAnim(layer: l, elapsed: 0, duration: 0.20))
        displayLink?.isPaused = false
    }

    func spawnLineFlash(isRow: Bool, index: Int, globalBoardFrame: CGRect, color: UIColor) {
        let localBoard = convertGlobalRect(globalBoardFrame)
        guard localBoard.width > 0 else { return }

        let step = (localBoard.width + GameViewModel.boardGap) / CGFloat(GameViewModel.gridSize)
        let cell = step - GameViewModel.boardGap
        let thicknessScale: CGFloat = 1.15

        let glow = acquireLayer()
        glow.backgroundColor = color.withAlphaComponent(0.55).cgColor
        glow.cornerRadius = 8

        let core = acquireLayer()
        core.backgroundColor = UIColor.white.withAlphaComponent(0.92).cgColor
        core.cornerRadius = 6

        let rect: CGRect
        if isRow {
            let cy = localBoard.minY + CGFloat(index) * step + cell / 2
            let h = max(4, cell * thicknessScale)
            rect = CGRect(x: localBoard.minX, y: cy - h / 2, width: localBoard.width, height: h)
        } else {
            let cx = localBoard.minX + CGFloat(index) * step + cell / 2
            let w = max(4, cell * thicknessScale)
            rect = CGRect(x: cx - w / 2, y: localBoard.minY, width: w, height: localBoard.height)
        }

        let coreRect = rect.insetBy(
            dx: isRow ? 0 : rect.width * 0.28,
            dy: isRow ? rect.height * 0.28 : 0
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = rect
        core.frame = coreRect
        effectsLayer.addSublayer(glow)
        effectsLayer.addSublayer(core)
        CATransaction.commit()

        lineFlashes.append(LineFlashAnim(
            glowLayer: glow,
            coreLayer: core,
            isRow: isRow,
            baseLength: isRow ? localBoard.width : localBoard.height,
            cellSize: cell,
            alpha: 1.0,
            thicknessScale: thicknessScale
        ))
        displayLink?.isPaused = false
    }

    func spawnBurst(globalCenter: CGPoint, color: UIColor, count: Int) {
        let local = convertGlobalPoint(globalCenter)
        let kinds: [ParticleKind] = [.sparkle, .circle, .square]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<count {
            let angle = Double.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 2.0...6.2)
            let pSize = CGFloat.random(in: 5...10)
            let pColor: UIColor = (i == 0) ? .white : color
            let kind = kinds[i % kinds.count]
            let sprite = TileSpriteCache.shared.particleSprite(kind: kind, color: pColor)

            let l = acquireLayer()
            l.contents = sprite.cgImage
            l.contentsScale = sprite.scale
            l.bounds = CGRect(origin: .zero, size: sprite.size)
            l.position = local
            let scaleFactor = pSize / 14.0
            let rot = Double.random(in: 0...(2 * .pi))
            l.transform = CATransform3DConcat(
                CATransform3DMakeRotation(CGFloat(rot), 0, 0, 1),
                CATransform3DMakeScale(scaleFactor, scaleFactor, 1)
            )
            effectsLayer.addSublayer(l)

            particles.append(ParticleAnim(
                layer: l,
                x: local.x,
                y: local.y,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed - 1.6,
                scaleFactor: scaleFactor,
                alpha: 1.0,
                rotation: rot,
                vr: Double.random(in: -0.22...0.22)
            ))
        }
        CATransaction.commit()
        displayLink?.isPaused = false
    }

    func spawnCelebrationSparkles(globalBoardFrame: CGRect) {
        let localBoard = convertGlobalRect(globalBoardFrame)
        guard localBoard.width > 0 else { return }

        let palette: [UIColor] = [
            UIColor(hex: 0xFFE047),
            UIColor(hex: 0x4EF2FF),
            UIColor(hex: 0xFF5E6C),
            .white
        ]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for _ in 0..<28 {
            let rx = CGFloat.random(in: localBoard.minX...localBoard.maxX)
            let ry = CGFloat.random(in: (localBoard.minY - 30)...(localBoard.minY + localBoard.height * 0.45))
            let angle = Double.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 1.8...5.8)
            let pSize = CGFloat.random(in: 6...12)
            let pColor = palette.randomElement() ?? .yellow
            let sprite = TileSpriteCache.shared.particleSprite(kind: .sparkle, color: pColor)

            let l = acquireLayer()
            l.contents = sprite.cgImage
            l.contentsScale = sprite.scale
            l.bounds = CGRect(origin: .zero, size: sprite.size)
            l.position = CGPoint(x: rx, y: ry)
            let scaleFactor = pSize / 14.0
            let rot = Double.random(in: 0...(2 * .pi))
            l.transform = CATransform3DConcat(
                CATransform3DMakeRotation(CGFloat(rot), 0, 0, 1),
                CATransform3DMakeScale(scaleFactor, scaleFactor, 1)
            )
            effectsLayer.addSublayer(l)

            particles.append(ParticleAnim(
                layer: l,
                x: rx,
                y: ry,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed - 2.4,
                scaleFactor: scaleFactor,
                alpha: 1.0,
                rotation: rot,
                vr: Double.random(in: -0.25...0.25)
            ))
        }
        CATransaction.commit()
        displayLink?.isPaused = false
    }

    func spawnFloatingPopup(text: String, globalCenter: CGPoint, color: UIColor) {
        let local = convertGlobalPoint(globalCenter)
        let img = TileSpriteCache.shared.renderPopupImage(text: text, color: color)

        let l = acquireLayer()
        l.contents = img.cgImage
        l.contentsScale = img.scale
        l.bounds = CGRect(origin: .zero, size: img.size)
        l.position = local
        l.opacity = 1.0
        l.transform = CATransaction.disableTransformScale(0.85)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectsLayer.addSublayer(l)
        CATransaction.commit()

        popups.append(PopupAnim(layer: l, x: local.x, y: local.y, alpha: 1.0, scale: 0.85))
        displayLink?.isPaused = false
    }

    // MARK: Frame Stepper (60–120fps)

    private func stepFrame(_ link: CADisplayLink) {
        let rawDt = link.targetTimestamp - link.timestamp
        let dt = min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0)
        let step = CGFloat(dt * 60.0)
        let dStep = Double(step)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 1. Step Drag Spring Physics
        var dragNeedsFrames = false
        switch dragMode {
        case .idle:
            break
        case .dragging:
            stepSpring(value: &liftOffset, velocity: &liftVel, target: targetLiftOffset, stiffness: 740, damping: 44, dt: dt)
            stepSpring(value: &dragScale, velocity: &scaleVel, target: targetScale, stiffness: 740, damping: 44, dt: dt)
            applyDragTransform()

            if abs(targetLiftOffset - liftOffset) > 0.1 || abs(liftVel) > 0.5 ||
               abs(targetScale - dragScale) > 0.001 || abs(scaleVel) > 0.01 {
                dragNeedsFrames = true
            } else {
                liftOffset = targetLiftOffset
                dragScale = targetScale
                applyDragTransform()
            }

        case .snappingBack:
            stepSpring(value: &dragPos.x, velocity: &dragVel.x, target: dragTargetPos.x, stiffness: 520, damping: 38, dt: dt)
            stepSpring(value: &dragPos.y, velocity: &dragVel.y, target: dragTargetPos.y, stiffness: 520, damping: 38, dt: dt)
            stepSpring(value: &liftOffset, velocity: &liftVel, target: targetLiftOffset, stiffness: 520, damping: 38, dt: dt)
            stepSpring(value: &dragScale, velocity: &scaleVel, target: targetScale, stiffness: 520, damping: 38, dt: dt)
            applyDragTransform()

            let dist = hypot(dragTargetPos.x - dragPos.x, dragTargetPos.y - dragPos.y)
            let speed = hypot(dragVel.x, dragVel.y)
            if dist < 0.6 && speed < 8.0 && abs(liftOffset - targetLiftOffset) < 0.6 && abs(dragScale - targetScale) < 0.008 {
                let done = snapBackCompletion
                snapBackCompletion = nil
                dragMode = .idle
                dragLayer.isHidden = true
                dragLayer.contents = nil
                CATransaction.commit()
                done?()
                pauseIfIdle()
                return
            } else {
                dragNeedsFrames = true
            }
        }

        // 2. Step Clearing Tiles
        if !clearingTiles.isEmpty {
            for i in stride(from: clearingTiles.count - 1, through: 0, by: -1) {
                clearingTiles[i].elapsed += dt
                let t = min(1.0, clearingTiles[i].elapsed / clearingTiles[i].duration)
                if t >= 1.0 {
                    recycleLayer(clearingTiles[i].layer)
                    clearingTiles.remove(at: i)
                } else {
                    let ease = 1.0 - pow(1.0 - t, 3.0) // easeOutCubic
                    let s = CGFloat(1.06 + (0.15 - 1.06) * ease)
                    clearingTiles[i].layer.transform = CATransaction.disableTransformScale(s)
                    clearingTiles[i].layer.opacity = Float(1.0 - ease)
                }
            }
        }

        // 3. Step Line Flashes
        if !lineFlashes.isEmpty {
            let alphaDecay = pow(0.85, dStep)
            let scaleDecay = pow(0.95, step)
            for i in stride(from: lineFlashes.count - 1, through: 0, by: -1) {
                lineFlashes[i].alpha *= alphaDecay
                lineFlashes[i].thicknessScale *= scaleDecay
                let a = lineFlashes[i].alpha
                if a < 0.03 {
                    recycleLayer(lineFlashes[i].glowLayer)
                    recycleLayer(lineFlashes[i].coreLayer)
                    lineFlashes.remove(at: i)
                } else {
                    let f = lineFlashes[i]
                    let thickness = max(4.0, f.cellSize * f.thicknessScale)
                    let scaleRatio = thickness / max(1.0, f.cellSize * 1.15)
                    let t = f.isRow
                        ? CATransform3DMakeScale(1.0, scaleRatio, 1.0)
                        : CATransform3DMakeScale(scaleRatio, 1.0, 1.0)
                    f.glowLayer.transform = t
                    f.glowLayer.opacity = Float(a)
                    f.coreLayer.transform = t
                    f.coreLayer.opacity = Float(a)
                }
            }
        }

        // 4. Step Particles
        if !particles.isEmpty {
            let vxDrag = pow(0.985, step)
            let alphaDecay = pow(0.93, dStep)
            for i in stride(from: particles.count - 1, through: 0, by: -1) {
                particles[i].x += particles[i].vx * step
                particles[i].y += particles[i].vy * step
                particles[i].vy += 0.20 * step
                particles[i].vx *= vxDrag
                particles[i].rotation += particles[i].vr * dStep
                particles[i].alpha *= alphaDecay

                if particles[i].alpha < 0.04 {
                    recycleLayer(particles[i].layer)
                    particles.remove(at: i)
                } else {
                    let p = particles[i]
                    let l = p.layer
                    l.position = CGPoint(x: p.x, y: p.y)
                    l.opacity = Float(p.alpha)
                    l.transform = CATransform3DConcat(
                        CATransform3DMakeRotation(CGFloat(p.rotation), 0, 0, 1),
                        CATransform3DMakeScale(p.scaleFactor, p.scaleFactor, 1)
                    )
                }
            }
        }

        // 5. Step Floating Score Popups
        if !popups.isEmpty {
            let alphaDecay = pow(0.95, dStep)
            for i in stride(from: popups.count - 1, through: 0, by: -1) {
                popups[i].y -= 1.3 * step
                popups[i].alpha *= alphaDecay
                popups[i].scale = min(1.18, popups[i].scale + 0.025 * step)

                if popups[i].alpha < 0.04 {
                    recycleLayer(popups[i].layer)
                    popups.remove(at: i)
                } else {
                    let pop = popups[i]
                    pop.layer.position = CGPoint(x: pop.x, y: pop.y)
                    pop.layer.opacity = Float(pop.alpha)
                    pop.layer.transform = CATransaction.disableTransformScale(pop.scale)
                }
            }
        }

        CATransaction.commit()

        if !dragNeedsFrames && clearingTiles.isEmpty && lineFlashes.isEmpty && particles.isEmpty && popups.isEmpty {
            displayLink?.isPaused = true
        }
    }

    private func pauseIfIdle() {
        let dragActive = (dragMode == .snappingBack)
        if !dragActive && clearingTiles.isEmpty && lineFlashes.isEmpty && particles.isEmpty && popups.isEmpty {
            displayLink?.isPaused = true
        }
    }

    private func stepSpring(
        value: inout CGFloat,
        velocity: inout CGFloat,
        target: CGFloat,
        stiffness: CGFloat,
        damping: CGFloat,
        dt: CFTimeInterval
    ) {
        let subSteps = 2
        let subDt = CGFloat(dt) / CGFloat(subSteps)
        for _ in 0..<subSteps {
            let force = (target - value) * stiffness
            let accel = force - velocity * damping
            velocity += accel * subDt
            value += velocity * subDt
        }
    }
}

private extension CATransaction {
    static func disableTransformScale(_ s: CGFloat) -> CATransform3D {
        CATransform3DMakeScale(s, s, 1.0)
    }
}

// MARK: - Stage Engine Bridge

@MainActor
final class StageRenderEngine {
    fileprivate weak var view: StageOverlayUIView?
    var activeSlot: Int? = nil

    func beginDrag(slot: Int, piece: BlockPiece, globalLocation: CGPoint, cellSize: CGFloat, miniScale: CGFloat) {
        activeSlot = slot
        view?.beginDrag(piece: piece, globalLocation: globalLocation, cellSize: cellSize, miniScale: miniScale)
    }

    func updateFinger(globalLocation: CGPoint) {
        view?.updateDragFinger(globalLocation: globalLocation)
    }

    func snapBack(toGlobal: CGPoint, miniScale: CGFloat, onComplete: @escaping () -> Void) {
        activeSlot = nil
        view?.snapBack(toGlobal: toGlobal, miniScale: miniScale, onComplete: onComplete)
    }

    func clearDragImmediately() {
        activeSlot = nil
        view?.clearDragImmediately()
    }

    func clearAllEffects() {
        view?.clearAllEffects()
    }

    func spawnClearingTile(globalCenter: CGPoint, color: BlockColor, cellSize: CGFloat) {
        view?.spawnClearingTile(globalCenter: globalCenter, color: color, cellSize: cellSize)
    }

    func spawnLineFlash(isRow: Bool, index: Int, globalBoardFrame: CGRect, color: UIColor) {
        view?.spawnLineFlash(isRow: isRow, index: index, globalBoardFrame: globalBoardFrame, color: color)
    }

    func spawnBurst(globalCenter: CGPoint, color: UIColor, count: Int) {
        view?.spawnBurst(globalCenter: globalCenter, color: color, count: count)
    }

    func spawnCelebrationSparkles(globalBoardFrame: CGRect) {
        view?.spawnCelebrationSparkles(globalBoardFrame: globalBoardFrame)
    }

    func spawnFloatingPopup(text: String, globalCenter: CGPoint, color: UIColor) {
        view?.spawnFloatingPopup(text: text, globalCenter: globalCenter, color: color)
    }
}

struct StageOverlayView: UIViewRepresentable {
    let engine: StageRenderEngine

    func makeUIView(context: Context) -> StageOverlayUIView {
        let v = StageOverlayUIView()
        engine.view = v
        return v
    }

    func updateUIView(_ uiView: StageOverlayUIView, context: Context) {
        engine.view = uiView
    }
}

// MARK: - Isolated Fine-Grained Observable States

@MainActor
final class HeaderState: ObservableObject {
    @Published var bestScore: Int = UserDefaults.standard.integer(forKey: "bb_best")
    @Published var soundOn: Bool = UserDefaults.standard.object(forKey: "bb_sound") as? Bool ?? true
}

@MainActor
final class ScoreState: ObservableObject {
    @Published var score: Int = 0
    @Published var combo: Int = 0
}

@MainActor
final class BoardState: ObservableObject {
    @Published var cells: [[BoardCellRenderState]] = Array(
        repeating: Array(repeating: .empty, count: GameViewModel.gridSize),
        count: GameViewModel.gridSize
    )
    @Published var cellSize: CGFloat = 38
    @Published var boardShakeTrigger: CGFloat = 0
}

@MainActor
final class TrayState: ObservableObject {
    @Published var tray: [BlockPiece?] = [nil, nil, nil]
    @Published var hiddenTraySlot: Int? = nil
    @Published var trayGeneration: Int = 0
}

@MainActor
final class OverlayState: ObservableObject {
    @Published var floatBanner: String? = nil
    @Published var isGameOver: Bool = false
    @Published var finalScore: Int = 0
    @Published var finalBest: Int = 0
}

// MARK: - GameViewModel (Coordinating State Without Triggering Global Re-renders)

@MainActor
final class GameViewModel {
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

    let headerState = HeaderState()
    let scoreState = ScoreState()
    let boardState = BoardState()
    let trayState = TrayState()
    let overlayState = OverlayState()
    let stageEngine = StageRenderEngine()

    private var board: [[BlockColor?]] = Array(
        repeating: Array(repeating: nil, count: gridSize),
        count: gridSize
    )
    private var ghostCells: [GridPos: BlockColor] = [:]
    private var willClearCells: Set<GridPos> = []

    private var boardFrame: CGRect = .zero
    private var traySlotFrames: [Int: CGRect] = [:]
    private var snapPos: GridPos? = nil
    private var lastDragCenterGlobal: CGPoint = .zero
    private var movesWithoutClear: Int = 0
    private var hasCelebratedBest: Bool = false

    private let saveQueue = DispatchQueue(label: "com.custom.blockblast.save", qos: .utility)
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
        guard frame.width > 0 else { return }
        if abs(boardFrame.minX - frame.minX) > 0.5 ||
           abs(boardFrame.minY - frame.minY) > 0.5 ||
           abs(boardFrame.width - frame.width) > 0.5 ||
           abs(boardFrame.height - frame.height) > 0.5 {
            boardFrame = frame
            let size = cellSize
            if abs(boardState.cellSize - size) > 0.25 {
                boardState.cellSize = size
            }
            TileSpriteCache.shared.warmUpBoardSprites(cellSize: size)
        }
    }

    func updateTraySlotFrame(slot: Int, frame: CGRect) {
        guard frame.width > 0 else { return }
        if let old = traySlotFrames[slot],
           abs(old.minX - frame.minX) < 0.5 &&
           abs(old.minY - frame.minY) < 0.5 &&
           abs(old.width - frame.width) < 0.5 {
            return
        }
        traySlotFrames[slot] = frame
    }

    func toggleSound() {
        headerState.soundOn.toggle()
        UserDefaults.standard.set(headerState.soundOn, forKey: "bb_sound")
        if headerState.soundOn { SoundEngine.shared.buttonTap() }
    }

    func startNewGame(userInitiated: Bool = false) {
        board = Array(repeating: Array(repeating: nil, count: Self.gridSize), count: Self.gridSize)
        ghostCells.removeAll()
        willClearCells.removeAll()
        snapPos = nil

        scoreState.score = 0
        scoreState.combo = 0
        movesWithoutClear = 0
        hasCelebratedBest = false
        overlayState.isGameOver = false
        overlayState.floatBanner = nil
        trayState.hiddenTraySlot = nil

        stageEngine.clearDragImmediately()
        stageEngine.clearAllEffects()

        spawnTray()
        syncBoardRenderCells()
        saveState()

        if userInitiated && headerState.soundOn {
            SoundEngine.shared.buttonTap()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                SoundEngine.shared.traySpawn()
            }
        }
    }

    private func syncBoardRenderCells() {
        var next = boardState.cells
        for r in 0..<Self.gridSize {
            for c in 0..<Self.gridSize {
                let pos = GridPos(r: r, c: c)
                let isHighlighted = willClearCells.contains(pos)
                if let col = board[r][c] {
                    next[r][c] = .filled(col, highlighted: isHighlighted)
                } else if let ghost = ghostCells[pos] {
                    next[r][c] = .ghost(ghost, highlighted: isHighlighted)
                } else {
                    next[r][c] = .empty
                }
            }
        }
        boardState.cells = next
    }

    private func randomPiece() -> BlockPiece {
        BlockPiece(shape: shapes.randomElement() ?? [[1]], color: BlockColor.allCases.randomElement() ?? .blue)
    }

    private func spawnTray() {
        defer { trayState.trayGeneration += 1 }
        for _ in 0..<15 {
            let candidate = [randomPiece(), randomPiece(), randomPiece()]
            if candidate.contains(where: { canPlaceAnywhere($0.shape) }) {
                trayState.tray = candidate
                return
            }
        }
        trayState.tray = [randomPiece(), randomPiece(), randomPiece()]
    }

    private func canPlace(_ shape: [[Int]], row startR: Int, col startC: Int) -> Bool {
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
        trayState.tray.allSatisfy { piece in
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

    func handleDragChanged(slot: Int, globalLocation: CGPoint) {
        guard let piece = trayState.tray[slot], boardFrame.width > 0 else { return }

        if stageEngine.activeSlot != slot {
            trayState.hiddenTraySlot = slot
            snapPos = nil
            stageEngine.beginDrag(
                slot: slot,
                piece: piece,
                globalLocation: globalLocation,
                cellSize: cellSize,
                miniScale: miniScale(for: piece)
            )
            lightHaptic.impactOccurred()
            lightHaptic.prepare()
            if headerState.soundOn { SoundEngine.shared.pickup() }
        } else {
            stageEngine.updateFinger(globalLocation: globalLocation)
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
            syncBoardRenderCells()
        } else if !ghostCells.isEmpty || !willClearCells.isEmpty {
            ghostCells = [:]
            willClearCells = []
            syncBoardRenderCells()
        }
    }

    func handleDragEnded() {
        guard let slot = stageEngine.activeSlot,
              let piece = trayState.tray[slot] else {
            stageEngine.clearDragImmediately()
            trayState.hiddenTraySlot = nil
            snapPos = nil
            if !ghostCells.isEmpty || !willClearCells.isEmpty {
                ghostCells = [:]
                willClearCells = []
                syncBoardRenderCells()
            }
            return
        }

        let currentSnap = snapPos
        let wasOnBoard = boardFrame.insetBy(dx: -16, dy: -16).contains(lastDragCenterGlobal)

        snapPos = nil
        ghostCells = [:]
        willClearCells = []

        if let pos = currentSnap, canPlace(piece.shape, row: pos.r, col: pos.c) {
            stageEngine.clearDragImmediately()
            trayState.hiddenTraySlot = nil
            placePiece(slot: slot, piece: piece, startR: pos.r, startC: pos.c)
        } else {
            syncBoardRenderCells()
            if wasOnBoard && headerState.soundOn {
                SoundEngine.shared.invalidDrop()
            }
            if let slotFrame = traySlotFrames[slot] {
                let targetGlobal = CGPoint(x: slotFrame.midX, y: slotFrame.midY)
                stageEngine.snapBack(toGlobal: targetGlobal, miniScale: miniScale(for: piece)) { [weak self] in
                    if self?.trayState.hiddenTraySlot == slot {
                        self?.trayState.hiddenTraySlot = nil
                    }
                }
            } else {
                stageEngine.clearDragImmediately()
                trayState.hiddenTraySlot = nil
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
        trayState.tray[slot] = nil
        scoreState.score += placedCount

        let fullRows = (0..<Self.gridSize).filter { r in board[r].allSatisfy { $0 != nil } }
        let fullCols = (0..<Self.gridSize).filter { c in (0..<Self.gridSize).allSatisfy { board[$0][c] != nil } }
        let totalLines = fullRows.count + fullCols.count

        if totalLines > 0 {
            scoreState.combo += 1
            movesWithoutClear = 0
            let bonus = totalLines * 10 * scoreState.combo + (totalLines >= 2 ? totalLines * 5 : 0)
            scoreState.score += bonus

            var toClear = Set<GridPos>()
            for r in fullRows { for c in 0..<Self.gridSize { toClear.insert(GridPos(r: r, c: c)) } }
            for c in fullCols { for r in 0..<Self.gridSize { toClear.insert(GridPos(r: r, c: c)) } }

            let cellStep = (boardFrame.width + Self.boardGap) / CGFloat(Self.gridSize)
            let cSize = cellStep - Self.boardGap

            for r in fullRows {
                stageEngine.spawnLineFlash(isRow: true, index: r, globalBoardFrame: boardFrame, color: piece.color.uiFlatColor)
            }
            for c in fullCols {
                stageEngine.spawnLineFlash(isRow: false, index: c, globalBoardFrame: boardFrame, color: piece.color.uiFlatColor)
            }

            var sumX: CGFloat = 0
            var sumY: CGFloat = 0
            for p in toClear {
                let cx = boardFrame.minX + CGFloat(p.c) * cellStep + cSize / 2
                let cy = boardFrame.minY + CGFloat(p.r) * cellStep + cSize / 2
                let center = CGPoint(x: cx, y: cy)
                sumX += cx
                sumY += cy
                if let col = board[p.r][p.c] {
                    stageEngine.spawnClearingTile(globalCenter: center, color: col, cellSize: cSize)
                    stageEngine.spawnBurst(globalCenter: center, color: col.uiFlatColor, count: totalLines >= 2 ? 8 : 6)
                }
                board[p.r][p.c] = nil
            }

            if !toClear.isEmpty {
                let avgCenter = CGPoint(x: sumX / CGFloat(toClear.count), y: sumY / CGFloat(toClear.count))
                let popupColor = scoreState.combo >= 2 ? UIColor(hex: 0x4EF2FF) : UIColor(hex: 0xFFE047)
                stageEngine.spawnFloatingPopup(text: "+\(placedCount + bonus)", globalCenter: avgCenter, color: popupColor)
            }

            notifyHaptic.notificationOccurred(.success)
            notifyHaptic.prepare()
            if headerState.soundOn { SoundEngine.shared.clear(level: scoreState.combo + totalLines - 1) }
            if totalLines >= 2 || scoreState.combo >= 2 { triggerBoardShake() }

            if scoreState.combo >= 2 {
                showBanner("COMBO x\(scoreState.combo)! +\(bonus)")
            } else if totalLines >= 2 {
                showBanner(totalLines >= 3 ? "TUYỆT ĐỈNH! ✨" : "XUẤT SẮC! ✨")
            }
        } else {
            mediumHaptic.impactOccurred()
            mediumHaptic.prepare()
            if headerState.soundOn { SoundEngine.shared.place() }
            movesWithoutClear += 1
            if movesWithoutClear >= 3 { scoreState.combo = 0 }
        }

        syncBoardRenderCells()

        let previousBest = headerState.bestScore
        if scoreState.score > headerState.bestScore {
            headerState.bestScore = scoreState.score
            UserDefaults.standard.set(headerState.bestScore, forKey: "bb_best")
            if previousBest > 0 && !hasCelebratedBest {
                hasCelebratedBest = true
                stageEngine.spawnCelebrationSparkles(globalBoardFrame: boardFrame)
                if headerState.soundOn {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        SoundEngine.shared.newRecord()
                    }
                }
                if overlayState.floatBanner == nil { showBanner("KỶ LỤC MỚI! 👑") }
            }
        }

        if trayState.tray.allSatisfy({ $0 == nil }) {
            spawnTray()
            if headerState.soundOn {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    SoundEngine.shared.traySpawn()
                }
            }
        }
        saveState()

        if checkGameOver() {
            let finalScore = scoreState.score
            let finalBest = headerState.bestScore
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                if self.headerState.soundOn { SoundEngine.shared.gameOver() }
                self.overlayState.finalScore = finalScore
                self.overlayState.finalBest = finalBest
                self.overlayState.isGameOver = true
            }
        }
    }

    private func triggerBoardShake() {
        withAnimation(.linear(duration: 0.24)) {
            boardState.boardShakeTrigger += 1
        }
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
            overlayState.floatBanner = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in
            if self?.overlayState.floatBanner == text {
                withAnimation(.easeOut(duration: 0.2)) {
                    self?.overlayState.floatBanner = nil
                }
            }
        }
    }

    private func saveState() {
        let rawBoard = board.map { row in row.map { $0?.rawValue } }
        let traySnapshot = trayState.tray
        let scoreSnapshot = scoreState.score
        let comboSnapshot = scoreState.combo
        let movesSnapshot = movesWithoutClear

        saveQueue.async {
            let state = SavedState(
                board: rawBoard,
                tray: traySnapshot,
                score: scoreSnapshot,
                combo: comboSnapshot,
                movesWithoutClear: movesSnapshot
            )
            if let data = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(data, forKey: "bb_state")
            }
        }
    }

    private func loadOrNewGame() {
        if let data = UserDefaults.standard.data(forKey: "bb_state"),
           let state = try? JSONDecoder().decode(SavedState.self, from: data),
           state.board.count == Self.gridSize {
            board = state.board.map { row in row.map { $0.flatMap(BlockColor.init(rawValue:)) } }
            trayState.tray = state.tray
            scoreState.score = state.score
            scoreState.combo = state.combo
            movesWithoutClear = state.movesWithoutClear
            syncBoardRenderCells()
            if checkGameOver() {
                overlayState.finalScore = scoreState.score
                overlayState.finalBest = headerState.bestScore
                overlayState.isGameOver = true
            }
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

// MARK: - Zero-CPU CoreAnimation Starfield Background

private final class StarfieldUIView: UIView {
    private struct StarSpec {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let duration: Double
        let delay: Double
        let color: UIColor
    }

    private let baseGradient = CAGradientLayer()
    private let topGlowGradient = CAGradientLayer()
    private var starLayers: [(CALayer, StarSpec)] = []

    private let specs: [StarSpec] = [
        StarSpec(x: 0.08, y: 0.07, size: 3.0, duration: 1.9, delay: 0.0, color: .white),
        StarSpec(x: 0.22, y: 0.14, size: 2.2, duration: 2.4, delay: 0.5, color: UIColor(hex: 0x4EF2FF)),
        StarSpec(x: 0.42, y: 0.05, size: 2.8, duration: 2.1, delay: 0.2, color: UIColor(hex: 0xFFE047)),
        StarSpec(x: 0.68, y: 0.09, size: 2.0, duration: 2.7, delay: 0.8, color: .white),
        StarSpec(x: 0.89, y: 0.06, size: 3.2, duration: 1.8, delay: 0.3, color: UIColor(hex: 0x4EF2FF)),
        StarSpec(x: 0.93, y: 0.22, size: 2.4, duration: 2.3, delay: 1.1, color: .white),
        StarSpec(x: 0.05, y: 0.28, size: 2.6, duration: 2.5, delay: 0.4, color: UIColor(hex: 0xFFE047)),
        StarSpec(x: 0.14, y: 0.48, size: 2.0, duration: 2.8, delay: 0.9, color: .white),
        StarSpec(x: 0.91, y: 0.52, size: 2.8, duration: 2.0, delay: 0.6, color: UIColor(hex: 0x4EF2FF)),
        StarSpec(x: 0.07, y: 0.72, size: 3.0, duration: 2.2, delay: 1.2, color: UIColor(hex: 0xC06CFF)),
        StarSpec(x: 0.85, y: 0.74, size: 2.5, duration: 2.6, delay: 0.1, color: UIColor(hex: 0xFFE047)),
        StarSpec(x: 0.24, y: 0.88, size: 2.2, duration: 2.1, delay: 0.7, color: .white),
        StarSpec(x: 0.52, y: 0.93, size: 2.8, duration: 2.4, delay: 0.3, color: UIColor(hex: 0x4EF2FF)),
        StarSpec(x: 0.78, y: 0.90, size: 2.4, duration: 1.9, delay: 1.0, color: .white),
        StarSpec(x: 0.35, y: 0.20, size: 1.8, duration: 2.9, delay: 0.4, color: .white),
        StarSpec(x: 0.74, y: 0.18, size: 2.2, duration: 2.2, delay: 0.7, color: UIColor(hex: 0xFFE047))
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        baseGradient.colors = [
            UIColor(hex: 0x1F366E).cgColor,
            UIColor(hex: 0x122249).cgColor,
            UIColor(hex: 0x0A1328).cgColor
        ]
        baseGradient.startPoint = CGPoint(x: 0.5, y: 0.0)
        baseGradient.endPoint = CGPoint(x: 0.5, y: 1.0)
        layer.addSublayer(baseGradient)

        topGlowGradient.type = .radial
        topGlowGradient.colors = [
            UIColor(hex: 0x32D7FF, alpha: 0.14).cgColor,
            UIColor.clear.cgColor
        ]
        topGlowGradient.startPoint = CGPoint(x: 0.5, y: 0.0)
        topGlowGradient.endPoint = CGPoint(x: 1.0, y: 0.55)
        layer.addSublayer(topGlowGradient)

        let now = CACurrentMediaTime()
        for spec in specs {
            let container = CALayer()
            let haloSide = spec.size * 2.6
            container.bounds = CGRect(x: 0, y: 0, width: haloSide, height: haloSide)

            let halo = CALayer()
            halo.bounds = container.bounds
            halo.position = CGPoint(x: haloSide * 0.5, y: haloSide * 0.5)
            halo.cornerRadius = haloSide * 0.5
            halo.backgroundColor = spec.color.withAlphaComponent(0.26).cgColor
            container.addSublayer(halo)

            let core = CALayer()
            core.bounds = CGRect(x: 0, y: 0, width: spec.size, height: spec.size)
            core.position = CGPoint(x: haloSide * 0.5, y: haloSide * 0.5)
            core.cornerRadius = spec.size * 0.5
            core.backgroundColor = spec.color.cgColor
            container.addSublayer(core)

            let opacityAnim = CABasicAnimation(keyPath: "opacity")
            opacityAnim.fromValue = 0.20
            opacityAnim.toValue = 0.90
            opacityAnim.duration = spec.duration
            opacityAnim.autoreverses = true
            opacityAnim.repeatCount = .infinity
            opacityAnim.beginTime = now + spec.delay
            opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            opacityAnim.isRemovedOnCompletion = false

            let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
            scaleAnim.fromValue = 0.78
            scaleAnim.toValue = 1.22
            scaleAnim.duration = spec.duration
            scaleAnim.autoreverses = true
            scaleAnim.repeatCount = .infinity
            scaleAnim.beginTime = now + spec.delay
            scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scaleAnim.isRemovedOnCompletion = false

            container.add(opacityAnim, forKey: "twinkleOpacity")
            container.add(scaleAnim, forKey: "twinkleScale")

            layer.addSublayer(container)
            starLayers.append((container, spec))
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradient.frame = bounds
        topGlowGradient.frame = bounds
        for (starLayer, spec) in starLayers {
            starLayer.position = CGPoint(x: bounds.width * spec.x, y: bounds.height * spec.y)
        }
        CATransaction.commit()
    }
}

struct StarfieldBackgroundView: UIViewRepresentable {
    func makeUIView(context: Context) -> StarfieldUIView { StarfieldUIView() }
    func updateUIView(_ uiView: StarfieldUIView, context: Context) {}
}

// MARK: - Hardware ShadowPath Board Background (Zero Re-blur During Shake)

private final class BoardShadowUIView: UIView {
    private let cyanGlowLayer = CALayer()
    private let dropShadowLayer = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        cyanGlowLayer.backgroundColor = UIColor(hex: 0x0B1326).cgColor
        cyanGlowLayer.cornerRadius = 18
        cyanGlowLayer.shadowColor = UIColor(hex: 0x32D7FF).cgColor
        cyanGlowLayer.shadowOpacity = 0.14
        cyanGlowLayer.shadowRadius = 18
        cyanGlowLayer.shadowOffset = .zero

        dropShadowLayer.backgroundColor = UIColor(hex: 0x0B1326).cgColor
        dropShadowLayer.cornerRadius = 18
        dropShadowLayer.shadowColor = UIColor.black.cgColor
        dropShadowLayer.shadowOpacity = 0.50
        dropShadowLayer.shadowRadius = 16
        dropShadowLayer.shadowOffset = CGSize(width: 0, height: 8)

        layer.addSublayer(dropShadowLayer)
        layer.addSublayer(cyanGlowLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: 18).cgPath
        dropShadowLayer.frame = bounds
        dropShadowLayer.shadowPath = path
        cyanGlowLayer.frame = bounds
        cyanGlowLayer.shadowPath = path
        CATransaction.commit()
    }
}

private struct BoardShadowBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> BoardShadowUIView { BoardShadowUIView() }
    func updateUIView(_ uiView: BoardShadowUIView, context: Context) {}
}

// MARK: - Isolated Subviews

private struct HeaderView: View {
    @ObservedObject var state: HeaderState
    let onToggleSound: () -> Void
    let onNewGame: () -> Void

    var body: some View {
        HStack {
            HStack(spacing: 6) {
                Text("👑")
                Text("\(state.bestScore)")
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
                Button(action: onToggleSound) {
                    Image(systemName: state.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Button(action: onNewGame) {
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
}

private struct ScoreView: View {
    @ObservedObject var state: ScoreState

    var body: some View {
        VStack(spacing: 4) {
            Text("\(state.score)")
                .font(.system(size: 48, weight: .black, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [.white, Color(hex: 0xCFE8FF)], startPoint: .top, endPoint: .bottom)
                )
                .shadow(color: Color(hex: 0x4EF2FF).opacity(0.28), radius: 10, y: 2)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

            Text(state.combo >= 2 ? "🔥 COMBO x\(state.combo)" : " ")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundColor(Color(hex: 0x4EF2FF))
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(state.combo >= 2 ? Color(hex: 0x4EF2FF).opacity(0.16) : Color.clear)
                .clipShape(Capsule())
                .shadow(color: Color(hex: 0x4EF2FF).opacity(state.combo >= 2 ? 0.6 : 0), radius: 8)
                .opacity(state.combo >= 2 ? 1 : 0)
        }
    }
}

private struct BoardCellView: View, Equatable {
    let state: BoardCellRenderState
    let cellSize: CGFloat

    static func == (lhs: BoardCellView, rhs: BoardCellView) -> Bool {
        lhs.state == rhs.state && abs(lhs.cellSize - rhs.cellSize) < 0.25
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(hex: 0x172546))

            switch state {
            case .empty:
                EmptyView()
            case .filled(let color, let highlighted):
                if highlighted {
                    let glowSide = cellSize + TileSpriteCache.highlightGlowPadding * 2
                    Image(uiImage: TileSpriteCache.shared.boardHighlighted(color, cellSize: cellSize))
                        .resizable()
                        .frame(width: glowSide, height: glowSide)
                        .scaleEffect(1.03)
                        .allowsHitTesting(false)
                } else {
                    Image(uiImage: TileSpriteCache.shared.boardNormal(color, cellSize: cellSize))
                        .resizable()
                }
            case .ghost(let color, let highlighted):
                if highlighted {
                    let glowSide = cellSize + TileSpriteCache.highlightGlowPadding * 2
                    Image(uiImage: TileSpriteCache.shared.boardGhostHighlighted(color, cellSize: cellSize))
                        .resizable()
                        .frame(width: glowSide, height: glowSide)
                        .scaleEffect(1.03)
                        .allowsHitTesting(false)
                } else {
                    Image(uiImage: TileSpriteCache.shared.boardGhost(color, cellSize: cellSize))
                        .resizable()
                }
            }
        }
        .frame(width: cellSize, height: cellSize)
    }
}

private struct BoardView: View {
    @ObservedObject var state: BoardState
    let onFrameChange: (CGRect) -> Void

    var body: some View {
        VStack(spacing: GameViewModel.boardGap) {
            ForEach(0..<GameViewModel.gridSize, id: \.self) { r in
                HStack(spacing: GameViewModel.boardGap) {
                    ForEach(0..<GameViewModel.gridSize, id: \.self) { c in
                        BoardCellView(state: state.cells[r][c], cellSize: state.cellSize)
                            .equatable()
                    }
                }
            }
        }
        .background(GeometryReader { geo in
            let frame = geo.frame(in: .global)
            Color.clear
                .onAppear {
                    DispatchQueue.main.async { onFrameChange(frame) }
                }
                .preference(key: BoardFrameKey.self, value: frame)
        })
        .onPreferenceChange(BoardFrameKey.self) { newFrame in
            onFrameChange(newFrame)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(10)
        .drawingGroup()
        .background(BoardShadowBackground())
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
        .modifier(ShakeEffect(animatableData: state.boardShakeTrigger))
    }
}

private struct TrayView: View {
    @ObservedObject var state: TrayState
    let onSlotFrame: (Int, CGRect) -> Void
    let onDragChanged: (Int, CGPoint) -> Void
    let onDragEnded: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { slot in
                traySlotView(slot: slot)
            }
        }
        .frame(height: 112)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func traySlotView(slot: Int) -> some View {
        let piece = state.tray[slot]
        let isHidden = state.hiddenTraySlot == slot
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

            if let piece, !isHidden {
                let miniSize: CGFloat = max(piece.rows, piece.cols) >= 4 ? 13 : 16
                VStack(spacing: 2) {
                    ForEach(0..<piece.rows, id: \.self) { r in
                        HStack(spacing: 2) {
                            ForEach(0..<piece.cols, id: \.self) { c in
                                if piece.shape[r][c] == 1 {
                                    Image(uiImage: TileSpriteCache.shared.miniTile(piece.color, size: miniSize))
                                        .resizable()
                                        .frame(width: miniSize, height: miniSize)
                                } else {
                                    Color.clear.frame(width: miniSize, height: miniSize)
                                }
                            }
                        }
                    }
                }
                .drawingGroup()
                .id("\(slot)-\(state.trayGeneration)")
                .transition(.scale(scale: 0.45).combined(with: .opacity))
                .animation(.spring(response: 0.36, dampingFraction: 0.68), value: state.trayGeneration)
            }
        }
        .background(
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                Color.clear
                    .onAppear { onSlotFrame(slot, frame) }
                    .onChange(of: frame) { newFrame in
                        onSlotFrame(slot, newFrame)
                    }
            }
        )
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    onDragChanged(slot, value.location)
                }
                .onEnded { _ in
                    onDragEnded()
                }
        )
    }
}

private struct BannerAndGameOverOverlay: View {
    @ObservedObject var state: OverlayState
    let onRestart: () -> Void

    var body: some View {
        ZStack {
            if let banner = state.floatBanner {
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
                    .padding(28)
                    .drawingGroup()
                    .transition(.scale(scale: 0.55).combined(with: .opacity))
                    .allowsHitTesting(false)
            }

            if state.isGameOver {
                ZStack {
                    Color.black.opacity(0.75).ignoresSafeArea()
                    VStack(spacing: 16) {
                        Text("HẾT LƯỢT!")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundColor(Color(hex: 0xFF6B78))
                        VStack(spacing: 4) {
                            Text("ĐIỂM CỦA BẠN")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                            Text("\(state.finalScore)")
                                .font(.system(size: 46, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                        }
                        Text("👑 Kỷ lục: \(state.finalBest)")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(Color(hex: 0xFFD54F))
                        Button(action: onRestart) {
                            Text("CHƠI LẠI")
                                .font(.system(size: 19, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    LinearGradient(
                                        colors: [Color(hex: 0x4CD964), Color(hex: 0x21A638)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .shadow(color: Color(hex: 0x157526), radius: 0, y: 5)
                        }
                        .padding(.top, 6)
                    }
                    .padding(24)
                    .frame(maxWidth: 310)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0x21376B), Color(hex: 0x142246)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 2)
                    )
                    .shadow(color: .black.opacity(0.6), radius: 24)
                }
            }
        }
    }
}

// MARK: - Main GameView (Static Root Shell — Never Re-evaluates During Gameplay)

struct GameView: View {
    @State private var vm = GameViewModel()

    var body: some View {
        ZStack {
            StarfieldBackgroundView()
                .ignoresSafeArea()

            VStack(spacing: 12) {
                HeaderView(
                    state: vm.headerState,
                    onToggleSound: { vm.toggleSound() },
                    onNewGame: { vm.startNewGame(userInitiated: true) }
                )

                ScoreView(state: vm.scoreState)

                BoardView(
                    state: vm.boardState,
                    onFrameChange: { vm.updateBoardFrame($0) }
                )

                Spacer(minLength: 4)

                TrayView(
                    state: vm.trayState,
                    onSlotFrame: { vm.updateTraySlotFrame(slot: $0, frame: $1) },
                    onDragChanged: { vm.handleDragChanged(slot: $0, globalLocation: $1) },
                    onDragEnded: { vm.handleDragEnded() }
                )
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: 440)

            StageOverlayView(engine: vm.stageEngine)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            BannerAndGameOverOverlay(
                state: vm.overlayState,
                onRestart: { vm.startNewGame(userInitiated: true) }
            )
        }
    }
}