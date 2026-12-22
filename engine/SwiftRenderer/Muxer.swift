import AVFoundation
import CoreMedia
import Foundation

// Mixes a single language's voice cues + optional ambient bed + whooshes into one clean M4A.
func renderMixedLanguageM4A(
    track: LanguageTrack,
    videoDuration: CMTime,
    ambientPath: String?,
    musicVolume: Double,
    whooshPath: String?,
    keyframeStarts: [Double],
    outURL: URL
) throws {
    let fm = FileManager.default
    try? fm.removeItem(at: outURL)
    let comp = AVMutableComposition()
    var mixParams: [AVMutableAudioMixInputParameters] = []

    if let vTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        for cue in track.cues where !cue.audioPath.isEmpty && fm.fileExists(atPath: cue.audioPath) {
            let a = AVURLAsset(url: URL(fileURLWithPath: cue.audioPath))
            if let sa = a.tracks(withMediaType: .audio).first {
                try? vTrack.insertTimeRange(CMTimeRange(start: .zero, duration: a.duration), of: sa, at: CMTime(seconds: cue.start, preferredTimescale: 44100))
            }
        }
    }

    if let amb = ambientPath, fm.fileExists(atPath: amb),
       let ambTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        let a = AVURLAsset(url: URL(fileURLWithPath: amb))
        if let sa = a.tracks(withMediaType: .audio).first, a.duration.seconds > 0.2 {
            var cursor = CMTime.zero
            while cursor < videoDuration {
                let slice = CMTimeMinimum(a.duration, CMTimeSubtract(videoDuration, cursor))
                try? ambTrack.insertTimeRange(CMTimeRange(start: .zero, duration: slice), of: sa, at: cursor)
                cursor = CMTimeAdd(cursor, slice)
            }
            let vol = Float(max(0.0, min(1.0, musicVolume)))
            let p = AVMutableAudioMixInputParameters(track: ambTrack)
            let fadeIn = CMTime(seconds: min(1.5, videoDuration.seconds * 0.1), preferredTimescale: 44100)
            let fadeOutDur = min(2.4, videoDuration.seconds * 0.15)
            let fadeOutStart = CMTime(seconds: max(0.0, videoDuration.seconds - fadeOutDur), preferredTimescale: 44100)
            p.setVolumeRamp(fromStartVolume: 0.0, toEndVolume: vol, timeRange: CMTimeRange(start: .zero, duration: fadeIn))
            p.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0.0, timeRange: CMTimeRange(start: fadeOutStart, duration: CMTime(seconds: fadeOutDur, preferredTimescale: 44100)))
            mixParams.append(p)
        }
    }

    if let wp = whooshPath, fm.fileExists(atPath: wp),
       let wTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
        let a = AVURLAsset(url: URL(fileURLWithPath: wp))
        if let sa = a.tracks(withMediaType: .audio).first {
            for (idx, st) in keyframeStarts.enumerated() where idx > 0 {
                try? wTrack.insertTimeRange(CMTimeRange(start: .zero, duration: a.duration), of: sa, at: CMTime(seconds: st, preferredTimescale: 44100))
            }
        }
    }

    guard let exp = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetAppleM4A) else {
        throw NSError(domain: "MorphMuxer", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cannot create M4A exporter"])
    }
    if !mixParams.isEmpty {
        let mix = AVMutableAudioMix()
        mix.inputParameters = mixParams
        exp.audioMix = mix
    }
    exp.outputURL = outURL
    exp.outputFileType = .m4a
    let sem = DispatchSemaphore(value: 0)
    exp.exportAsynchronously { sem.signal() }
    sem.wait()
    guard exp.status == .completed else {
        throw exp.error ?? NSError(domain: "MorphMuxer", code: 11, userInfo: [NSLocalizedDescriptionKey: "M4A mix export failed"])
    }
}

private func isoTag(for code: String) -> String {
    switch code.lowercased() {
    case "en", "eng": return "en"
    case "hi", "hin": return "hi"
    default: return code.lowercased()
    }
}

// Writes 1 video track + N selectable alternate-group language audio tracks into a single MP4.
func muxSelectableLanguageMP4(
    silentVideoPath: String,
    deck: ResolvedDeck,
    tracks: [LanguageTrack],
    finalPath: String
) throws {
    let fm = FileManager.default
    let vidAsset = AVURLAsset(url: URL(fileURLWithPath: silentVideoPath))
    guard let srcV = vidAsset.tracks(withMediaType: .video).first else {
        throw NSError(domain: "MorphMuxer", code: 12, userInfo: [NSLocalizedDescriptionKey: "Missing video track"])
    }

    var mixedURLs: [URL] = []
    let kfStarts = deck.keyframes.map { $0.start }
    for (idx, tr) in tracks.enumerated() {
        let url = URL(fileURLWithPath: "\(finalPath).lang_\(idx)_\(tr.code).m4a")
        print("Mixing language track \(idx + 1)/\(tracks.count): \(tr.label) [\(tr.code)]...")
        try renderMixedLanguageM4A(
            track: tr, videoDuration: vidAsset.duration,
            ambientPath: deck.ambientPath, musicVolume: deck.musicVolume ?? 1.0,
            whooshPath: deck.whooshPath, keyframeStarts: kfStarts, outURL: url
        )
        mixedURLs.append(url)
    }

    // Build AVAssetReader + AVAssetWriter so every audio track stays SEPARATE (no mixdown!)
    try? fm.removeItem(atPath: finalPath)
    let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: finalPath), fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true

    let vReader = try AVAssetReader(asset: vidAsset)
    let vOut = AVAssetReaderTrackOutput(track: srcV, outputSettings: nil)
    vOut.alwaysCopiesSampleData = false
    vReader.add(vOut)

    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: srcV.formatDescriptions.first as! CMFormatDescription?)
    vIn.expectsMediaDataInRealTime = false
    writer.add(vIn)

    var aReaders: [(AVAssetReader, AVAssetReaderTrackOutput, AVAssetWriterInput)] = []
    for (idx, url) in mixedURLs.enumerated() {
        let tr = tracks[idx]
        let asset = AVURLAsset(url: url)
        guard let sa = asset.tracks(withMediaType: .audio).first else { continue }
        let ar = try AVAssetReader(asset: asset)
        let ao = AVAssetReaderTrackOutput(track: sa, outputSettings: nil)
        ao.alwaysCopiesSampleData = false
        ar.add(ao)

        let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: sa.formatDescriptions.first as! CMFormatDescription?)
        ai.expectsMediaDataInRealTime = false
        ai.languageCode = tr.code.count == 2 ? (tr.code == "en" ? "eng" : (tr.code == "hi" ? "hin" : tr.code)) : tr.code
        ai.extendedLanguageTag = isoTag(for: tr.code)
        ai.marksOutputTrackAsEnabled = (idx == 0)

        // Human-readable track name metadata (visible in QuickTime / VLC / IINA audio picker!)
        let nameMeta = AVMutableMetadataItem()
        nameMeta.keySpace = .common
        nameMeta.key = AVMetadataKey.commonKeyTitle as NSString
        nameMeta.value = tr.label as NSString
        ai.metadata = [nameMeta]
        writer.add(ai)
        aReaders.append((ar, ao, ai))
    }

    // All audio tracks are kept separate; studio.py tags ISO BMFF tkhd alternate_group=1 for player language pickers.

    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    vReader.startReading()
    for (ar, _, _) in aReaders { ar.startReading() }

    let group = DispatchGroup()
    let pump = { (name: String, out: AVAssetReaderTrackOutput, inp: AVAssetWriterInput) in
        group.enter()
        let q = DispatchQueue(label: "mux.\(name)")
        inp.requestMediaDataWhenReady(on: q) {
            while inp.isReadyForMoreMediaData {
                if let buf = out.copyNextSampleBuffer() {
                    inp.append(buf)
                } else {
                    inp.markAsFinished()
                    group.leave()
                    break
                }
            }
        }
    }

    pump("video", vOut, vIn)
    for (idx, (_, ao, ai)) in aReaders.enumerated() {
        pump("audio\(idx)", ao, ai)
    }
    group.wait()

    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()

    for url in mixedURLs { try? fm.removeItem(at: url) }
    guard writer.status == .completed else {
        throw writer.error ?? NSError(domain: "MorphMuxer", code: 13, userInfo: [NSLocalizedDescriptionKey: "Multi-track MP4 write failed"])
    }
}
