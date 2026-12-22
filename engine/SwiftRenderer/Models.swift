import AppKit
import CoreGraphics
import Foundation

// MARK: - Resolved Deck Schema (produced by studio.py + tts_sync.py)
struct WordTiming: Codable {
    let word: String
    let start: Double
    let end: Double
}

struct CameraState: Codable {
    let cx: Double
    let cy: Double
    let zoom: Double
}

struct MorphObject: Codable {
    let id: String
    let kind: String          // "box" | "pill" | "text" | "code" | "badge" | "lock" | "bar"
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let radius: Double?
    let fill: String?
    let stroke: String?
    let strokeWidth: Double?
    let glow: String?
    let alpha: Double?
    let text: String?
    let subtext: String?
    let textColor: String?
    let fontSize: Double?
    let fontStyle: String?    // "ui" | "mono"
    let align: String?        // "left" | "center" | "right"
    let bold: Bool?
    let lines: [String]?
    let activeLines: [Int]?
    let highlightColor: String?
    let progress: Double?     // 0..1 for "bar"
    let locked: Bool?         // for "lock"
    let imagePath: String?    // for "image" (PNG, JPG, WebP, SVG)
    let fit: String?          // "contain" (default) | "cover"
    let zIndex: Int?
}

struct MorphArrow: Codable {
    let id: String
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double
    let color: String?
    let width: Double?
    let dashed: Bool?
    let head: Bool?
    let curve: Double?        // optional quadratic bend (-1..1 ratio of length)
    let elbow: Bool?          // optional right-angle Z connector
    let alpha: Double?
}

struct MorphPacket: Codable {
    let id: String
    let points: [[Double]]
    let color: String
    let label: String?
    let speed: Double?
    let radius: Double?
    let phase: Double?
    let alpha: Double?
}

struct Keyframe: Codable {
    let id: String
    let tag: String?
    let title: String?
    let narration: String
    let audioPath: String
    let start: Double
    let end: Double
    let duration: Double
    let morphDuration: Double
    let narrationStart: Double
    let narrationEnd: Double
    let words: [WordTiming]
    let camera: CameraState
    let objects: [MorphObject]
    let arrows: [MorphArrow]
    let packets: [MorphPacket]
}

struct LanguageCue: Codable {
    let audioPath: String
    let start: Double
}

struct LanguageTrack: Codable {
    let code: String          // ISO 639-1/2 e.g. "en", "hi"
    let label: String         // e.g. "English", "Hindi"
    let cues: [LanguageCue]
}

struct ResolvedDeck: Codable {
    let title: String
    let width: Int
    let height: Int
    let fps: Int
    let bgColor: String
    let bgAccentA: String
    let bgAccentB: String
    let captions: Bool
    let whooshPath: String?
    let ambientPath: String?
    let musicVolume: Double?
    let totalDuration: Double
    let keyframes: [Keyframe]
    let audioTracks: [LanguageTrack]?
}

// MARK: - Color & Math Helpers
func parseHex(_ hex: String?, fallback: NSColor = .white) -> NSColor {
    guard var s = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
        return fallback
    }
    if s.hasPrefix("#") { s.removeFirst() }
    if s == "none" || s == "transparent" { return .clear }
    var val: UInt64 = 0
    guard Scanner(string: s).scanHexInt64(&val) else { return fallback }
    if s.count == 6 {
        return NSColor(
            srgbRed: CGFloat((val >> 16) & 0xFF) / 255.0,
            green: CGFloat((val >> 8) & 0xFF) / 255.0,
            blue: CGFloat(val & 0xFF) / 255.0,
            alpha: 1.0
        )
    } else if s.count == 8 {
        return NSColor(
            srgbRed: CGFloat((val >> 24) & 0xFF) / 255.0,
            green: CGFloat((val >> 16) & 0xFF) / 255.0,
            blue: CGFloat((val >> 8) & 0xFF) / 255.0,
            alpha: CGFloat(val & 0xFF) / 255.0
        )
    }
    return fallback
}

func lerpColor(_ a: NSColor, _ b: NSColor, _ u: Double) -> NSColor {
    let t = CGFloat(max(0.0, min(1.0, u)))
    let c1 = a.usingColorSpace(.sRGB) ?? a
    let c2 = b.usingColorSpace(.sRGB) ?? b
    return NSColor(
        srgbRed: c1.redComponent + (c2.redComponent - c1.redComponent) * t,
        green: c1.greenComponent + (c2.greenComponent - c1.greenComponent) * t,
        blue: c1.blueComponent + (c2.blueComponent - c1.blueComponent) * t,
        alpha: c1.alphaComponent + (c2.alphaComponent - c1.alphaComponent) * t
    )
}

func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }
func lerp(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * clamp01(u) }
func easeInOutCubic(_ x: Double) -> Double {
    let u = clamp01(x)
    return u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
}
func easeOutCubic(_ x: Double) -> Double {
    let u = 1.0 - clamp01(x)
    return 1.0 - u * u * u
}
func easeOutQuint(_ x: Double) -> Double {
    let u = 1.0 - clamp01(x)
    return 1.0 - pow(u, 5)
}
