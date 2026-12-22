import AppKit
import CoreGraphics
import Foundation

// MARK: - Studio Background Pre-render
func makeStudioBackground(deck: ResolvedDeck) -> CGImage {
    let w = deck.width
    let h = deck.height
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil, width: w, height: h,
        bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )!
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)

    let bg = parseHex(deck.bgColor, fallback: NSColor(srgbRed: 0.043, green: 0.06, blue: 0.12, alpha: 1))
    let acA = parseHex(deck.bgAccentA, fallback: NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1))
    let acB = parseHex(deck.bgAccentB, fallback: NSColor(srgbRed: 0.65, green: 0.54, blue: 0.98, alpha: 1))

    ctx.setFillColor(bg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

    let g1 = CGGradient(colorsSpace: cs, colors: [acA.withAlphaComponent(0.13).cgColor, NSColor.clear.cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g1, startCenter: CGPoint(x: Double(w) * 0.2, y: Double(h) * 0.18), startRadius: 0, endCenter: CGPoint(x: Double(w) * 0.2, y: Double(h) * 0.18), endRadius: Double(max(w, h)) * 0.45, options: [])

    let g2 = CGGradient(colorsSpace: cs, colors: [acB.withAlphaComponent(0.11).cgColor, NSColor.clear.cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g2, startCenter: CGPoint(x: Double(w) * 0.82, y: Double(h) * 0.78), startRadius: 0, endCenter: CGPoint(x: Double(w) * 0.82, y: Double(h) * 0.78), endRadius: Double(max(w, h)) * 0.45, options: [])

    // Subtle dot grid
    ctx.setFillColor(NSColor(srgbRed: 0.6, green: 0.72, blue: 0.92, alpha: 0.075).cgColor)
    let step = 48
    for y in stride(from: 24, to: h, by: step) {
        for x in stride(from: 24, to: w, by: step) {
            ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
        }
    }

    // Cinema edge vignette
    let vig = CGGradient(colorsSpace: cs, colors: [NSColor.clear.cgColor, NSColor(srgbRed: 0.01, green: 0.015, blue: 0.04, alpha: 0.56).cgColor] as CFArray, locations: [0.55, 1.0])!
    ctx.drawRadialGradient(vig, startCenter: CGPoint(x: w / 2, y: h / 2), startRadius: Double(min(w, h)) * 0.28, endCenter: CGPoint(x: w / 2, y: h / 2), endRadius: Double(max(w, h)) * 0.68, options: [.drawsAfterEndLocation])

    return ctx.makeImage()!
}

// MARK: - Fonts & Alignment
func makeFont(size: CGFloat, style: String?, bold: Bool?) -> NSFont {
    let w: NSFont.Weight = (bold ?? false) ? .bold : .medium
    if style == "mono" {
        return NSFont.monospacedSystemFont(ofSize: size, weight: w)
    }
    return NSFont.systemFont(ofSize: size, weight: w)
}

func makeAlign(_ s: String?) -> NSTextAlignment {
    switch s {
    case "center": return .center
    case "right": return .right
    default: return .left
    }
}

// MARK: - Syntax Highlighting for Code Cards
private let kwSet: Set<String> = [
    "public", "private", "protected", "class", "interface", "void", "return", "while", "for",
    "if", "else", "new", "final", "static", "synchronized", "volatile", "try", "catch", "finally",
    "true", "false", "null", "import", "package", "def", "async", "await", "const", "let", "function"
]
private let tySet: Set<String> = [
    "boolean", "int", "long", "double", "float", "String", "Object", "Frame", "Thread",
    "AtomicInteger", "FrameExchanger", "SafeCounter", "BrokenCounter", "ReentrantLock"
]

func highlightCodeLine(_ line: String, font: NSFont) -> NSAttributedString {
    let out = NSMutableAttributedString()
    if let r = line.range(of: "//") {
        out.append(highlightCodeLine(String(line[..<r.lowerBound]), font: font))
        out.append(NSAttributedString(string: String(line[r.lowerBound...]), attributes: [.font: font, .foregroundColor: parseHex("#748CA8")]))
        return out
    }
    let chars = Array(line)
    var i = 0
    while i < chars.count {
        let ch = chars[i]
        if ch.isLetter || ch == "_" || ch == "@" {
            var j = i + 1
            while j < chars.count && (chars[j].isLetter || chars[j].isNumber || chars[j] == "_") { j += 1 }
            let tok = String(chars[i..<j])
            let col: NSColor
            if tok == "volatile" || tok.hasPrefix("@") { col = parseHex("#FBBF24") }
            else if tok == "synchronized" { col = parseHex("#34D399") }
            else if kwSet.contains(tok) { col = parseHex("#C492FB") }
            else if tySet.contains(tok) { col = parseHex("#38BDF8") }
            else { col = parseHex("#F1F5F9") }
            out.append(NSAttributedString(string: tok, attributes: [.font: font, .foregroundColor: col]))
            i = j
        } else if ch.isNumber {
            var j = i + 1
            while j < chars.count && (chars[j].isNumber || chars[j] == "_" || chars[j] == ".") { j += 1 }
            out.append(NSAttributedString(string: String(chars[i..<j]), attributes: [.font: font, .foregroundColor: parseHex("#FCD34D")]))
            i = j
        } else {
            out.append(NSAttributedString(string: String(ch), attributes: [.font: font, .foregroundColor: parseHex("#E2E8F0")]))
            i += 1
        }
    }
    return out
}

// MARK: - Primitive Drawing
func drawRoundedShape(
    _ ctx: CGContext, rect: CGRect, radius: CGFloat,
    fill: NSColor, stroke: NSColor, strokeW: CGFloat, glow: NSColor?
) {
    let r = min(radius, min(rect.width, rect.height) / 2)
    let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    ctx.saveGState()
    if let g = glow, g.alphaComponent > 0.02 {
        ctx.setShadow(offset: .zero, blur: 18, color: g.withAlphaComponent(min(0.65, g.alphaComponent)).cgColor)
    }
    if fill.alphaComponent > 0.01 {
        ctx.addPath(path)
        ctx.setFillColor(fill.cgColor)
        ctx.fillPath()
    }
    ctx.restoreGState()
    if strokeW > 0.1 && stroke.alphaComponent > 0.01 {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(strokeW)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

func drawLock(_ ctx: CGContext, rect: CGRect, color: NSColor, locked: Bool) {
    let size = min(rect.width, rect.height)
    let cx = rect.midX
    let cy = rect.midY
    ctx.saveGState()
    ctx.setStrokeColor(color.cgColor)
    ctx.setLineWidth(max(2.5, size * 0.11))
    ctx.setLineCap(.round)
    let shW = size * 0.44
    let shTop = locked ? cy - size * 0.42 : cy - size * 0.56
    ctx.addArc(center: CGPoint(x: cx, y: shTop + shW / 2), radius: shW / 2, startAngle: .pi, endAngle: 0, clockwise: false)
    ctx.move(to: CGPoint(x: cx - shW / 2, y: shTop + shW / 2))
    ctx.addLine(to: CGPoint(x: cx - shW / 2, y: cy - size * 0.04))
    if locked {
        ctx.move(to: CGPoint(x: cx + shW / 2, y: shTop + shW / 2))
        ctx.addLine(to: CGPoint(x: cx + shW / 2, y: cy - size * 0.04))
    }
    ctx.strokePath()
    let body = CGRect(x: cx - size * 0.36, y: cy - size * 0.06, width: size * 0.72, height: size * 0.50)
    drawRoundedShape(ctx, rect: body, radius: size * 0.13, fill: color.withAlphaComponent(0.24), stroke: color, strokeW: max(2.2, size * 0.09), glow: color.withAlphaComponent(0.4))
    ctx.setFillColor(color.cgColor)
    ctx.fillEllipse(in: CGRect(x: cx - size * 0.08, y: body.midY - size * 0.08, width: size * 0.16, height: size * 0.16))
    ctx.restoreGState()
}

// MARK: - Image Cache (PNG, JPG, WebP, SVG)
private var imageCache: [String: CGImage] = [:]

func loadCGImage(path: String) -> CGImage? {
    if let hit = imageCache[path] { return hit }
    guard let nsImg = NSImage(contentsOfFile: path) else { return nil }
    var rect = CGRect(origin: .zero, size: nsImg.size)
    guard let cg = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
    imageCache[path] = cg
    return cg
}

// MARK: - Interpolated Object Rendering
func drawInterpolatedObject(
    _ ctx: CGContext, from a: MorphObject?, to b: MorphObject?, u: Double
) {
    let e = easeInOutCubic(u)
    let src = b ?? a!
    let x: Double, y: Double, w: Double, h: Double, rad: Double, sw: Double, alpha: Double
    let fill: NSColor, stroke: NSColor, textCol: NSColor
    var glow: NSColor? = nil
    var textAlpha = 1.0
    var activeObj = src

    if let o1 = a, let o2 = b {
        // True PowerPoint MORPH!
        x = lerp(o1.x, o2.x, e)
        y = lerp(o1.y, o2.y, e)
        w = lerp(o1.w, o2.w, e)
        h = lerp(o1.h, o2.h, e)
        rad = lerp(o1.radius ?? 14, o2.radius ?? 14, e)
        sw = lerp(o1.strokeWidth ?? 2, o2.strokeWidth ?? 2, e)
        alpha = lerp(o1.alpha ?? 1.0, o2.alpha ?? 1.0, e)
        fill = lerpColor(parseHex(o1.fill, fallback: .clear), parseHex(o2.fill, fallback: .clear), e)
        stroke = lerpColor(parseHex(o1.stroke, fallback: .clear), parseHex(o2.stroke, fallback: .clear), e)
        textCol = lerpColor(parseHex(o1.textColor, fallback: .white), parseHex(o2.textColor, fallback: .white), e)
        if o1.glow != nil || o2.glow != nil {
            glow = lerpColor(parseHex(o1.glow, fallback: .clear), parseHex(o2.glow, fallback: .clear), e)
        }
        if o1.text != o2.text {
            if e < 0.45 {
                activeObj = o1
                textAlpha = 1.0 - (e / 0.45)
            } else {
                activeObj = o2
                textAlpha = (e - 0.45) / 0.55
            }
        } else {
            activeObj = o2
        }
    } else if let o2 = b {
        // Fade + subtle pop IN
        let s = easeOutQuint(u)
        let scale = 0.91 + 0.09 * s
        w = o2.w * scale
        h = o2.h * scale
        x = o2.x + (o2.w - w) / 2
        y = o2.y + (o2.h - h) / 2 + (1.0 - s) * 14
        rad = o2.radius ?? 14
        sw = o2.strokeWidth ?? 2
        alpha = (o2.alpha ?? 1.0) * s
        fill = parseHex(o2.fill, fallback: .clear)
        stroke = parseHex(o2.stroke, fallback: .clear)
        textCol = parseHex(o2.textColor, fallback: .white)
        glow = o2.glow != nil ? parseHex(o2.glow, fallback: .clear) : nil
        activeObj = o2
    } else {
        // Fade + subtle shrink OUT
        let o1 = a!
        let s = easeInOutCubic(u)
        let scale = 1.0 - 0.06 * s
        w = o1.w * scale
        h = o1.h * scale
        x = o1.x + (o1.w - w) / 2
        y = o1.y + (o1.h - h) / 2
        rad = o1.radius ?? 14
        sw = o1.strokeWidth ?? 2
        alpha = (o1.alpha ?? 1.0) * (1.0 - s)
        fill = parseHex(o1.fill, fallback: .clear)
        stroke = parseHex(o1.stroke, fallback: .clear)
        textCol = parseHex(o1.textColor, fallback: .white)
        glow = o1.glow != nil ? parseHex(o1.glow, fallback: .clear) : nil
        activeObj = o1
    }

    guard alpha > 0.01 else { return }
    let rect = CGRect(x: x, y: y, width: max(1, w), height: max(1, h))
    ctx.saveGState()
    ctx.setAlpha(CGFloat(alpha))

    switch activeObj.kind {
    case "image":
        let r = min(CGFloat(rad), min(rect.width, rect.height) / 2)
        let clipPath = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        if let g = glow, g.alphaComponent > 0.02 {
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 18, color: g.withAlphaComponent(min(0.65, g.alphaComponent)).cgColor)
            ctx.addPath(clipPath)
            ctx.setFillColor(NSColor(white: 0.08, alpha: 0.9).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        if fill.alphaComponent > 0.01 {
            ctx.setFillColor(fill.cgColor)
            ctx.fill(rect)
        }
        if let ip = activeObj.imagePath, let cg = loadCGImage(path: ip) {
            let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
            let rw = rect.width, rh = rect.height
            let scale = (activeObj.fit == "cover") ? max(rw / iw, rh / ih) : min(rw / iw, rh / ih)
            let dw = iw * scale, dh = ih * scale
            let dst = CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh)
            // Flip locally so CGImage draws right-side up in our flipped coordinate space
            ctx.translateBy(x: 0, y: dst.minY + dst.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(cg, in: dst)
        }
        ctx.restoreGState()
        if sw > 0.1 && stroke.alphaComponent > 0.01 {
            ctx.addPath(clipPath)
            ctx.setStrokeColor(stroke.cgColor)
            ctx.setLineWidth(CGFloat(sw))
            ctx.strokePath()
        }
    case "lock":
        drawLock(ctx, rect: rect, color: stroke.alphaComponent > 0.05 ? stroke : parseHex("#34D399"), locked: activeObj.locked ?? true)
    case "bar":
        drawRoundedShape(ctx, rect: rect, radius: rect.height / 2, fill: NSColor(white: 1, alpha: 0.09), stroke: .clear, strokeW: 0, glow: nil)
        let p = (a != nil && b != nil) ? lerp(a!.progress ?? 0, b!.progress ?? 0, e) : (b?.progress ?? a?.progress ?? 0) * easeOutCubic(u)
        let fw = max(14, rect.width * CGFloat(clamp01(p)))
        if p > 0.02 {
            drawRoundedShape(ctx, rect: CGRect(x: rect.minX, y: rect.minY, width: fw, height: rect.height), radius: rect.height / 2, fill: fill, stroke: stroke, strokeW: 0, glow: glow)
        }
    case "code":
        drawRoundedShape(ctx, rect: rect, radius: CGFloat(rad), fill: fill, stroke: stroke, strokeW: CGFloat(sw), glow: glow)
        // Title strip
        ctx.setFillColor(NSColor(srgbRed: 0.11, green: 0.15, blue: 0.25, alpha: 0.92).cgColor)
        ctx.fill(CGRect(x: rect.minX + 1, y: rect.minY + 1, width: rect.width - 2, height: 34))
        for (i, c) in ["#FB7185", "#FBBF24", "#34D399"].enumerated() {
            ctx.setFillColor(parseHex(c).cgColor)
            ctx.fillEllipse(in: CGRect(x: rect.minX + 14 + CGFloat(i) * 18, y: rect.minY + 12, width: 10, height: 10))
        }
        if let title = activeObj.text {
            let f = makeFont(size: 14, style: "mono", bold: true)
            (title as NSString).draw(at: CGPoint(x: rect.minX + 74, y: rect.minY + 8), withAttributes: [.font: f, .foregroundColor: parseHex("#94A3B8")])
        }
        let codeFont = makeFont(size: CGFloat(activeObj.fontSize ?? 17), style: "mono", bold: false)
        let lh = CGFloat((activeObj.fontSize ?? 17) * 1.62)
        let hiSet = Set(activeObj.activeLines ?? [])
        let hiCol = parseHex(activeObj.highlightColor, fallback: parseHex("#FBBF24"))
        if let lines = activeObj.lines {
            for (idx, line) in lines.enumerated() {
                let ly = rect.minY + 46 + CGFloat(idx) * lh
                if ly + lh > rect.maxY - 4 { break }
                if hiSet.contains(idx) {
                    ctx.setFillColor(hiCol.withAlphaComponent(0.20).cgColor)
                    ctx.fill(CGRect(x: rect.minX + 4, y: ly - 2, width: rect.width - 8, height: lh))
                    ctx.setFillColor(hiCol.cgColor)
                    ctx.fill(CGRect(x: rect.minX + 4, y: ly - 2, width: 4, height: lh))
                }
                highlightCodeLine(line, font: codeFont).draw(at: CGPoint(x: rect.minX + 18, y: ly))
            }
        }
    case "pill":
        drawRoundedShape(ctx, rect: rect, radius: rect.height / 2, fill: fill, stroke: stroke, strokeW: CGFloat(sw), glow: glow)
        if let txt = activeObj.text {
            let f = makeFont(size: CGFloat(activeObj.fontSize ?? 18), style: activeObj.fontStyle, bold: activeObj.bold ?? true)
            let pStyle = NSMutableParagraphStyle(); pStyle.alignment = .center
            let sz = (txt as NSString).size(withAttributes: [.font: f])
            let tr = CGRect(x: rect.minX + 6, y: rect.midY - sz.height / 2 - 1, width: rect.width - 12, height: sz.height + 4)
            (txt as NSString).draw(in: tr, withAttributes: [.font: f, .foregroundColor: textCol.withAlphaComponent(textCol.alphaComponent * CGFloat(textAlpha)), .paragraphStyle: pStyle])
        }
    case "badge":
        drawRoundedShape(ctx, rect: rect, radius: CGFloat(rad), fill: fill, stroke: stroke, strokeW: CGFloat(sw), glow: glow)
        if let txt = activeObj.text {
            let f = makeFont(size: CGFloat(activeObj.fontSize ?? 22), style: "mono", bold: true)
            let pStyle = NSMutableParagraphStyle(); pStyle.alignment = .center
            let sz = (txt as NSString).size(withAttributes: [.font: f])
            let tr = CGRect(x: rect.minX, y: rect.midY - sz.height / 2 - 1, width: rect.width, height: sz.height + 4)
            (txt as NSString).draw(in: tr, withAttributes: [.font: f, .foregroundColor: textCol.withAlphaComponent(textCol.alphaComponent * CGFloat(textAlpha)), .paragraphStyle: pStyle])
        }
    case "text":
        if let txt = activeObj.text {
            let f = makeFont(size: CGFloat(activeObj.fontSize ?? 26), style: activeObj.fontStyle, bold: activeObj.bold ?? true)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = makeAlign(activeObj.align ?? "center")
            pStyle.lineSpacing = 4
            (txt as NSString).draw(in: rect, withAttributes: [.font: f, .foregroundColor: textCol.withAlphaComponent(textCol.alphaComponent * CGFloat(textAlpha)), .paragraphStyle: pStyle])
        }
    default: // "box"
        drawRoundedShape(ctx, rect: rect, radius: CGFloat(rad), fill: fill, stroke: stroke, strokeW: CGFloat(sw), glow: glow)
        if let txt = activeObj.text {
            let f = makeFont(size: CGFloat(activeObj.fontSize ?? 22), style: activeObj.fontStyle, bold: activeObj.bold ?? true)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = makeAlign(activeObj.align ?? "center")
            pStyle.lineSpacing = 4
            let hasSub = (activeObj.subtext?.isEmpty == false)
            let sz = (txt as NSString).boundingRect(with: CGSize(width: rect.width - 24, height: rect.height), options: [.usesLineFragmentOrigin], attributes: [.font: f, .paragraphStyle: pStyle]).size
            let topY = hasSub ? rect.minY + 14 : rect.midY - sz.height / 2 - 1
            (txt as NSString).draw(in: CGRect(x: rect.minX + 12, y: topY, width: rect.width - 24, height: sz.height + 8), withAttributes: [.font: f, .foregroundColor: textCol.withAlphaComponent(textCol.alphaComponent * CGFloat(textAlpha)), .paragraphStyle: pStyle])
            if let sub = activeObj.subtext, !sub.isEmpty {
                let sf = makeFont(size: max(13, CGFloat((activeObj.fontSize ?? 22) * 0.72)), style: activeObj.fontStyle == "mono" ? "mono" : "ui", bold: false)
                let sy = topY + sz.height + 8
                (sub as NSString).draw(in: CGRect(x: rect.minX + 14, y: sy, width: rect.width - 28, height: max(20, rect.maxY - sy - 8)), withAttributes: [.font: sf, .foregroundColor: parseHex("#CBD5E1").withAlphaComponent(CGFloat(textAlpha)), .paragraphStyle: pStyle])
            }
        }
    }
    ctx.restoreGState()
}

// MARK: - Interpolated Arrows & Packets
func drawInterpolatedArrow(_ ctx: CGContext, from a: MorphArrow?, to b: MorphArrow?, u: Double) {
    let e = easeInOutCubic(u)
    let x1, y1, x2, y2, width, alpha: Double
    let col: NSColor
    let dashed: Bool
    let head: Bool
    let curve: Double
    let elbow: Bool
    var drawP = 1.0

    if let o1 = a, let o2 = b {
        x1 = lerp(o1.x1, o2.x1, e); y1 = lerp(o1.y1, o2.y1, e)
        x2 = lerp(o1.x2, o2.x2, e); y2 = lerp(o1.y2, o2.y2, e)
        width = lerp(o1.width ?? 3, o2.width ?? 3, e)
        alpha = lerp(o1.alpha ?? 1, o2.alpha ?? 1, e)
        col = lerpColor(parseHex(o1.color, fallback: .white), parseHex(o2.color, fallback: .white), e)
        dashed = o2.dashed ?? false
        head = o2.head ?? true
        curve = lerp(o1.curve ?? 0, o2.curve ?? 0, e)
        elbow = o2.elbow ?? false
    } else if let o2 = b {
        x1 = o2.x1; y1 = o2.y1; x2 = o2.x2; y2 = o2.y2
        width = o2.width ?? 3; alpha = o2.alpha ?? 1
        col = parseHex(o2.color, fallback: .white)
        dashed = o2.dashed ?? false; head = o2.head ?? true
        curve = o2.curve ?? 0; elbow = o2.elbow ?? false
        drawP = easeOutCubic(u)
    } else {
        let o1 = a!
        x1 = o1.x1; y1 = o1.y1; x2 = o1.x2; y2 = o1.y2
        width = o1.width ?? 3; alpha = (o1.alpha ?? 1) * (1.0 - e)
        col = parseHex(o1.color, fallback: .white)
        dashed = o1.dashed ?? false; head = o1.head ?? true
        curve = o1.curve ?? 0; elbow = o1.elbow ?? false
    }

    guard alpha > 0.02 && drawP > 0.02 else { return }
    let from = CGPoint(x: x1, y: y1)
    let targetEnd = CGPoint(x: x2, y: y2)
    let to = CGPoint(x: lerp(x1, x2, drawP), y: lerp(y1, y2, drawP))
    ctx.saveGState()
    ctx.setAlpha(CGFloat(alpha))
    ctx.setStrokeColor(col.cgColor)
    ctx.setFillColor(col.cgColor)
    ctx.setLineWidth(CGFloat(width))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    if dashed { ctx.setLineDash(phase: 0, lengths: [10, 8]) }

    var tip = to
    var ang = atan2(to.y - from.y, to.x - from.x)
    if elbow {
        let midX = (from.x + targetEnd.x) / 2
        let p1 = CGPoint(x: midX, y: from.y)
        let p2 = CGPoint(x: midX, y: targetEnd.y)
        ctx.move(to: from)
        ctx.addLine(to: p1)
        ctx.addLine(to: p2)
        ctx.addLine(to: targetEnd)
        ctx.strokePath()
        tip = targetEnd
        ang = atan2(targetEnd.y - p2.y, targetEnd.x - p2.x)
    } else if abs(curve) > 0.005 {
        let dx = targetEnd.x - from.x, dy = targetEnd.y - from.y
        let ctrl = CGPoint(x: (from.x + targetEnd.x) / 2 - dy * CGFloat(curve), y: (from.y + targetEnd.y) / 2 + dx * CGFloat(curve))
        ctx.move(to: from)
        ctx.addQuadCurve(to: targetEnd, control: ctrl)
        ctx.strokePath()
        tip = targetEnd
        ang = atan2(targetEnd.y - ctrl.y, targetEnd.x - ctrl.x)
    } else {
        ctx.move(to: from); ctx.addLine(to: to); ctx.strokePath()
    }
    ctx.setLineDash(phase: 0, lengths: [])

    if head && hypot(tip.x - from.x, tip.y - from.y) > 8 && drawP > 0.25 {
        let hs: CGFloat = 13
        ctx.move(to: tip)
        ctx.addLine(to: CGPoint(x: tip.x - hs * cos(ang - 0.46), y: tip.y - hs * sin(ang - 0.46)))
        ctx.addLine(to: CGPoint(x: tip.x - hs * cos(ang + 0.46), y: tip.y - hs * sin(ang + 0.46)))
        ctx.closePath(); ctx.fillPath()
    }
    ctx.restoreGState()
}

func drawLivePacket(_ ctx: CGContext, pkt: MorphPacket, t: Double, fade: Double) {
    guard pkt.points.count >= 2 && fade > 0.02 else { return }
    let pts = pkt.points.map { CGPoint(x: $0[0], y: $0[1]) }
    let spd = pkt.speed ?? 0.6
    let ph = pkt.phase ?? 0.0
    let u = fmod(max(0.0, t * spd + ph), 1.0)
    var lens: [CGFloat] = []; var total: CGFloat = 0
    for i in 0..<(pts.count - 1) {
        let d = hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y)
        lens.append(d); total += d
    }
    var dist = total * CGFloat(u); var pos = pts[0]
    for i in 0..<lens.count {
        if dist <= lens[i] || i == lens.count - 1 {
            let f = lens[i] > 0 ? dist / lens[i] : 0
            pos = CGPoint(x: pts[i].x + (pts[i + 1].x - pts[i].x) * f, y: pts[i].y + (pts[i + 1].y - pts[i].y) * f)
            break
        }
        dist -= lens[i]
    }
    let col = parseHex(pkt.color, fallback: parseHex("#FBBF24"))
    let r = CGFloat(pkt.radius ?? 9)
    ctx.saveGState()
    ctx.setAlpha(CGFloat((pkt.alpha ?? 1.0) * fade))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 16, color: col.cgColor)
    ctx.setFillColor(col.cgColor)
    ctx.fillEllipse(in: CGRect(x: pos.x - r, y: pos.y - r, width: r * 2, height: r * 2))
    ctx.restoreGState()
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: pos.x - r * 0.42, y: pos.y - r * 0.42, width: r * 0.84, height: r * 0.84))
    if let lbl = pkt.label, !lbl.isEmpty {
        let f = makeFont(size: 12, style: "mono", bold: true)
        let sz = (lbl as NSString).size(withAttributes: [.font: f])
        let pr = CGRect(x: pos.x - sz.width / 2 - 9, y: pos.y - 32, width: sz.width + 18, height: 22)
        drawRoundedShape(ctx, rect: pr, radius: 11, fill: col, stroke: .clear, strokeW: 0, glow: nil)
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        (lbl as NSString).draw(in: CGRect(x: pr.minX, y: pr.minY + 3, width: pr.width, height: 18), withAttributes: [.font: f, .foregroundColor: parseHex("#0B1020"), .paragraphStyle: ps])
    }
    ctx.restoreGState()
}

// MARK: - HUD Overlay (Minimal Chapter Tag + Floating Karaoke Captions + 5px Progress)
func drawOverlay(_ ctx: CGContext, deck: ResolvedDeck, kf: Keyframe, globalTime: Double) {
    let w = CGFloat(deck.width)
    let h = CGFloat(deck.height)

    // Top minimal chapter badge + title
    if let tag = kf.tag, !tag.isEmpty {
        let f = makeFont(size: 14, style: "mono", bold: true)
        let sz = (tag as NSString).size(withAttributes: [.font: f])
        let pr = CGRect(x: 48, y: 30, width: sz.width + 28, height: 30)
        drawRoundedShape(ctx, rect: pr, radius: 15, fill: parseHex("#0F172ACC"), stroke: parseHex("#38BDF877"), strokeW: 1.4, glow: nil)
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        (tag as NSString).draw(in: CGRect(x: pr.minX, y: pr.minY + 6, width: pr.width, height: 20), withAttributes: [.font: f, .foregroundColor: parseHex("#38BDF8"), .paragraphStyle: ps])
        if let ttl = kf.title, !ttl.isEmpty {
            let tf = makeFont(size: 24, style: "ui", bold: true)
            (ttl as NSString).draw(at: CGPoint(x: pr.maxX + 18, y: 29), withAttributes: [.font: tf, .foregroundColor: parseHex("#F1F5F9")])
        }
    }

    // Floating word-by-word karaoke captions
    if deck.captions && !kf.words.isEmpty && globalTime >= kf.narrationStart - 0.05 && globalTime <= kf.narrationEnd + 0.25 {
        let fadeIn = easeOutCubic((globalTime - kf.narrationStart) / 0.16)
        let fadeOut = 1.0 - easeOutCubic((globalTime - (kf.narrationEnd - 0.08)) / 0.22)
        let a = CGFloat(max(0.0, min(fadeIn, fadeOut)))
        if a > 0.02 {
            var activeIdx = 0
            for (i, wt) in kf.words.enumerated() {
                if globalTime >= wt.start { activeIdx = i }
            }
            let chunkSize = w > 1200 ? 7 : 4
            let cStart = (activeIdx / chunkSize) * chunkSize
            let cEnd = min(kf.words.count, cStart + chunkSize)
            let chunk = Array(kf.words[cStart..<cEnd])

            let baseF = makeFont(size: w > 1200 ? 32 : 40, style: "ui", bold: true)
            let actF = makeFont(size: w > 1200 ? 35 : 44, style: "ui", bold: true)
            let sh = NSShadow()
            sh.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.92)
            sh.shadowBlurRadius = 11
            sh.shadowOffset = NSSize(width: 0, height: -2)

            let sp: CGFloat = w > 1200 ? 14 : 16
            var ws: [CGFloat] = []; var tw: CGFloat = 0
            for (i, wt) in chunk.enumerated() {
                let sz = (wt.word as NSString).size(withAttributes: [.font: (cStart + i == activeIdx) ? actF : baseF])
                ws.append(sz.width); tw += sz.width + (i < chunk.count - 1 ? sp : 0)
            }

            let scrim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor.clear.cgColor, NSColor(srgbRed: 0.02, green: 0.03, blue: 0.06, alpha: 0.72 * a).cgColor] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(scrim, start: CGPoint(x: 0, y: h - 145), end: CGPoint(x: 0, y: h), options: [])

            ctx.saveGState(); ctx.setAlpha(a)
            var dx = (w - tw) / 2
            let dy = w > 1200 ? h - 80 : h - 220
            for (i, wt) in chunk.enumerated() {
                let absI = cStart + i
                let cur = absI == activeIdx
                let col = cur ? parseHex("#FBBF24") : (absI < activeIdx ? parseHex("#F8FAFC") : parseHex("#CBD5E1AA"))
                (wt.word as NSString).draw(at: CGPoint(x: dx, y: dy + (cur ? -3 : 0)), withAttributes: [.font: cur ? actF : baseF, .foregroundColor: col, .shadow: sh])
                dx += ws[i] + sp
            }
            ctx.restoreGState()
        }
    }

    // 5px bottom progress bar
    let pct = CGFloat(clamp01(globalTime / max(0.1, deck.totalDuration)))
    ctx.setFillColor(NSColor(white: 1, alpha: 0.1).cgColor)
    ctx.fill(CGRect(x: 0, y: h - 5, width: w, height: 5))
    let pg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [parseHex("#38BDF8").cgColor, parseHex("#FBBF24").cgColor, parseHex("#34D399").cgColor] as CFArray, locations: [0, 0.5, 1])!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: h - 5, width: w * pct, height: 5))
    ctx.drawLinearGradient(pg, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: h), options: [])
    ctx.restoreGState()
}
