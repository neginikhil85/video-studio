import AppKit
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

// Usage: morph_render <resolved_deck.json> <output.mp4> [snapshot_dir]
guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: morph_render <resolved_deck.json> <output.mp4> [snapshot_dir]\n", stderr)
    exit(1)
}
let deckPath = CommandLine.arguments[1]
let finalPath = CommandLine.arguments[2]
let snapDir = CommandLine.arguments.count >= 4 ? CommandLine.arguments[3] : nil
let tempPath = finalPath + ".silent.mp4"

func savePNG(_ img: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: path))
    }
}

func renderMorphFrame(
    ctx: CGContext, bg: CGImage, deck: ResolvedDeck,
    prevKF: Keyframe?, curKF: Keyframe, globalTime: Double
) {
    let w = CGFloat(deck.width)
    let h = CGFloat(deck.height)
    let localT = max(0.0, globalTime - curKF.start)
    let mDur = max(0.01, curKF.morphDuration)
    let u = prevKF == nil ? min(1.0, localT / min(0.55, mDur)) : min(1.0, localT / mDur)
    let camE = easeInOutCubic(u)

    ctx.saveGState()
    ctx.draw(bg, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.translateBy(x: 0, y: h)
    ctx.scaleBy(x: 1, y: -1)

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // Smooth camera pan & zoom between keyframes
    let cam = curKF.camera
    let pCam = prevKF?.camera ?? cam
    let cx = lerp(pCam.cx, cam.cx, camE)
    let cy = lerp(pCam.cy, cam.cy, camE)
    let zoom = lerp(pCam.zoom, cam.zoom, camE)

    ctx.saveGState()
    ctx.translateBy(x: w / 2, y: h / 2)
    ctx.scaleBy(x: CGFloat(zoom), y: CGFloat(zoom))
    ctx.translateBy(x: -CGFloat(cx), y: -CGFloat(cy))

    // Morph arrows
    let prevArrows = Dictionary(uniqueKeysWithValues: (prevKF?.arrows ?? []).map { ($0.id, $0) })
    let curArrows = Dictionary(uniqueKeysWithValues: curKF.arrows.map { ($0.id, $0) })
    let arrowIds = Array(Set(prevArrows.keys).union(curArrows.keys)).sorted()
    for aid in arrowIds {
        drawInterpolatedArrow(ctx, from: prevArrows[aid], to: curArrows[aid], u: u)
    }

    // Morph objects sorted by zIndex
    let prevObjs = Dictionary(uniqueKeysWithValues: (prevKF?.objects ?? []).map { ($0.id, $0) })
    let curObjs = Dictionary(uniqueKeysWithValues: curKF.objects.map { ($0.id, $0) })
    let objIds = Array(Set(prevObjs.keys).union(curObjs.keys)).sorted { a, b in
        let za = curObjs[a]?.zIndex ?? prevObjs[a]?.zIndex ?? 0
        let zb = curObjs[b]?.zIndex ?? prevObjs[b]?.zIndex ?? 0
        return za == zb ? a < b : za < zb
    }
    for oid in objIds {
        drawInterpolatedObject(ctx, from: prevObjs[oid], to: curObjs[oid], u: u)
    }

    // Animated packets fade in smoothly once morph settles
    let pktFade = easeOutCubic(clamp01((localT - mDur * 0.45) / 0.35))
    for pkt in curKF.packets {
        drawLivePacket(ctx, pkt: pkt, t: localT, fade: pktFade)
    }

    ctx.restoreGState()

    // Fixed HUD overlay (chapter tag + karaoke captions + progress bar)
    drawOverlay(ctx, deck: deck, kf: curKF, globalTime: globalTime)

    NSGraphicsContext.restoreGraphicsState()
    ctx.restoreGState()
}

do {
    let raw = try Data(contentsOf: URL(fileURLWithPath: deckPath))
    let deck = try JSONDecoder().decode(ResolvedDeck.self, from: raw)
    let bg = makeStudioBackground(deck: deck)

    let fm = FileManager.default
    try? fm.removeItem(atPath: tempPath)
    try? fm.removeItem(atPath: finalPath)
    if let sd = snapDir { try? fm.createDirectory(atPath: sd, withIntermediateDirectories: true) }

    let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: tempPath), fileType: .mp4)
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: deck.width,
        AVVideoHeightKey: deck.height,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 8_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: deck.fps * 2
        ]
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    let pbAttrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: deck.width,
        kCVPixelBufferHeightKey as String: deck.height,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
    ]
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: pbAttrs)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let totalFrames = Int(ceil(deck.totalDuration * Double(deck.fps)))
    let cs = CGColorSpaceCreateDeviceRGB()
    let bmInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    var kfIdx = 0
    var snapped = Set<String>()
    let t0 = Date()

    print("Morph Studio: encoding \(totalFrames) frames (\(deck.width)x\(deck.height) @ \(deck.fps) fps)...")
    for f in 0..<totalFrames {
        autoreleasepool {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            let gt = Double(f) / Double(deck.fps)
            while kfIdx < deck.keyframes.count - 1 && gt >= deck.keyframes[kfIdx].end { kfIdx += 1 }
            let cur = deck.keyframes[kfIdx]
            let prev = kfIdx > 0 ? deck.keyframes[kfIdx - 1] : nil

            guard let pool = adaptor.pixelBufferPool else { return }
            var pbOpt: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOpt)
            guard let pb = pbOpt else { return }

            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb),
               let ctx = CGContext(data: base, width: deck.width, height: deck.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: cs, bitmapInfo: bmInfo) {
                renderMorphFrame(ctx: ctx, bg: bg, deck: deck, prevKF: prev, curKF: cur, globalTime: gt)
                if let sd = snapDir, !snapped.contains(cur.id), gt >= cur.start + cur.duration * 0.65 {
                    if let img = ctx.makeImage() {
                        savePNG(img, to: "\(sd)/\(String(format: "%02d", kfIdx + 1))_\(cur.id).png")
                        snapped.insert(cur.id)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: Int64(f), timescale: CMTimeScale(deck.fps)))
        }
        if f > 0 && f % 600 == 0 {
            let pct = Double(f) / Double(totalFrames) * 100.0
            print(String(format: "  %d/%d (%.1f%%) — %.1fs", f, totalFrames, pct, Date().timeIntervalSince(t0)))
            fflush(stdout)
        }
    }

    input.markAsFinished()
    let sem1 = DispatchSemaphore(value: 0)
    writer.finishWriting { sem1.signal() }
    sem1.wait()
    guard writer.status == .completed else {
        throw writer.error ?? NSError(domain: "MorphStudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Encode failed"])
    }

    // Multi-language selectable audio tracks path (uses AVAssetWriter passthrough to keep tracks separate!)
    if let langTracks = deck.audioTracks, langTracks.count > 1 {
        try muxSelectableLanguageMP4(silentVideoPath: tempPath, deck: deck, tracks: langTracks, finalPath: finalPath)
        try? fm.removeItem(atPath: tempPath)
        print(String(format: "SUCCESS (multi-track %d langs): %@ (%.1fs total)", langTracks.count, finalPath, Date().timeIntervalSince(t0)))
        exit(0)
    }

    // Mux Video + Neural Voice + Ambient Bed + Transition Whooshes
    let comp = AVMutableComposition()
    let vidAsset = AVURLAsset(url: URL(fileURLWithPath: tempPath))
    guard let srcV = vidAsset.tracks(withMediaType: .video).first,
          let dstV = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
        throw NSError(domain: "MorphStudio", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing video track"])
    }
    try dstV.insertTimeRange(CMTimeRange(start: .zero, duration: vidAsset.duration), of: srcV, at: .zero)

    if let vTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        for kf in deck.keyframes where !kf.audioPath.isEmpty {
            let a = AVURLAsset(url: URL(fileURLWithPath: kf.audioPath))
            if let sa = a.tracks(withMediaType: .audio).first {
                try vTrack.insertTimeRange(CMTimeRange(start: .zero, duration: a.duration), of: sa, at: CMTime(seconds: kf.narrationStart, preferredTimescale: 44100))
            }
        }
    }
    var audioMixParams: [AVMutableAudioMixInputParameters] = []
    if let amb = deck.ambientPath, fm.fileExists(atPath: amb),
       let ambTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        let a = AVURLAsset(url: URL(fileURLWithPath: amb))
        if let sa = a.tracks(withMediaType: .audio).first, a.duration.seconds > 0.2 {
            // Loop cleanly if custom music file is shorter than video
            var cursor = CMTime.zero
            let total = vidAsset.duration
            while cursor < total {
                let rem = CMTimeSubtract(total, cursor)
                let slice = CMTimeMinimum(a.duration, rem)
                try? ambTrack.insertTimeRange(CMTimeRange(start: .zero, duration: slice), of: sa, at: cursor)
                cursor = CMTimeAdd(cursor, slice)
            }
            let vol = Float(max(0.0, min(1.0, deck.musicVolume ?? 1.0)))
            let params = AVMutableAudioMixInputParameters(track: ambTrack)
            let fadeIn = CMTime(seconds: min(1.5, total.seconds * 0.1), preferredTimescale: 44100)
            let fadeOutDur = min(2.4, total.seconds * 0.15)
            let fadeOutStart = CMTime(seconds: max(0.0, total.seconds - fadeOutDur), preferredTimescale: 44100)
            params.setVolumeRamp(fromStartVolume: 0.0, toEndVolume: vol, timeRange: CMTimeRange(start: .zero, duration: fadeIn))
            params.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0.0, timeRange: CMTimeRange(start: fadeOutStart, duration: CMTime(seconds: fadeOutDur, preferredTimescale: 44100)))
            audioMixParams.append(params)
        }
    }
    if let wp = deck.whooshPath, fm.fileExists(atPath: wp),
       let wTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        let a = AVURLAsset(url: URL(fileURLWithPath: wp))
        if let sa = a.tracks(withMediaType: .audio).first {
            for (idx, kf) in deck.keyframes.enumerated() where idx > 0 {
                try? wTrack.insertTimeRange(CMTimeRange(start: .zero, duration: a.duration), of: sa, at: CMTime(seconds: kf.start, preferredTimescale: 44100))
            }
        }
    }

    guard let exporter = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
        throw NSError(domain: "MorphStudio", code: 3, userInfo: [NSLocalizedDescriptionKey: "Exporter failed"])
    }
    if !audioMixParams.isEmpty {
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioMixParams
        exporter.audioMix = mix
    }
    exporter.outputURL = URL(fileURLWithPath: finalPath)
    exporter.outputFileType = .mp4
    exporter.shouldOptimizeForNetworkUse = true
    let sem2 = DispatchSemaphore(value: 0)
    exporter.exportAsynchronously { sem2.signal() }
    sem2.wait()
    guard exporter.status == .completed else {
        throw exporter.error ?? NSError(domain: "MorphStudio", code: 4, userInfo: [NSLocalizedDescriptionKey: "Export failed"])
    }
    try? fm.removeItem(atPath: tempPath)
    print(String(format: "SUCCESS: %@ (%.1fs total)", finalPath, Date().timeIntervalSince(t0)))
} catch {
    fputs("ERROR: \(error)\n", stderr)
    exit(1)
}
