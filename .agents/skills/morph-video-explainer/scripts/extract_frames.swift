#!/usr/bin/env swift
// Extract PNG preview frames at specified timestamps (seconds) from a rendered MP4.
// Usage: swift extract_frames.swift <video.mp4> <out_dir> <comma_separated_seconds>
import AVFoundation
import AppKit
import Foundation

guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: swift extract_frames.swift <video.mp4> <out_dir> <t1,t2,...>\n", stderr)
    exit(1)
}

let videoPath = CommandLine.arguments[1]
let outDir = CommandLine.arguments[2]
let times = CommandLine.arguments[3]
    .split(separator: ",")
    .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let asset = AVURLAsset(url: URL(fileURLWithPath: videoPath))
let semaphore = DispatchSemaphore(value: 0)

Task {
    let tracks = (try? await asset.load(.tracks)) ?? []
    for t in tracks {
        let size = (try? await t.load(.naturalSize)) ?? .zero
        let range = (try? await t.load(.timeRange)) ?? .zero
        let dur = CMTimeGetSeconds(range.duration)
        print(String(format: "Track %@: %.0fx%.0f (%.2fs)", t.mediaType.rawValue, size.width, size.height, dur))
    }

    let gen = AVAssetImageGenerator(asset: asset)
    gen.appliesPreferredTrackTransform = true
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)

    for (idx, sec) in times.enumerated() {
        let cm = CMTime(seconds: sec, preferredTimescale: 600)
        do {
            let (cg, _) = try await gen.image(at: cm)
            let rep = NSBitmapImageRep(cgImage: cg)
            if let data = rep.representation(using: .png, properties: [:]) {
                let name = String(format: "beat_%02d_%.0fs.png", idx + 1, sec)
                let outPath = "\(outDir)/\(name)"
                try data.write(to: URL(fileURLWithPath: outPath))
                print("Saved \(outPath)")
            }
        } catch {
            fputs("Failed at \(sec)s: \(error)\n", stderr)
        }
    }
    semaphore.signal()
}

semaphore.wait()
