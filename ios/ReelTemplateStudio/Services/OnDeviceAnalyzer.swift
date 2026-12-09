import AVFoundation
import CoreImage
import UIKit
import Vision

final class OnDeviceAnalyzer {
    static let shared = OnDeviceAnalyzer()
    private init() {}
    
    private struct RGBFrame {
        let time: Double
        let pixels: [UInt8] // w * h * 4 (RGBA)
        let luma: Double
        let sat: Double
        let warmth: Double
    }
    
    func analyzeLocalVideo(url: URL, title: String = "Reference Reel") async throws -> ReelTemplate {
        let asset = AVURLAsset(url: url)
        let durationCM = try await asset.load(.duration)
        let totalDuration = CMTimeGetSeconds(durationCM)
        guard totalDuration > 0.4 else {
            throw NSError(domain: "OnDeviceAnalyzer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Video is too short to analyze."])
        }
        
        // 1. Infer Aspect Ratio
        var aspectRatio: AspectRatioOption = .portrait9x16
        if let vTrack = try? await asset.loadTracks(withMediaType: .video).first {
            let nat = try await vTrack.load(.naturalSize)
            let xform = try await vTrack.load(.preferredTransform)
            let rect = CGRect(origin: .zero, size: nat).applying(xform)
            let ratio = abs(rect.width) / max(1, abs(rect.height))
            if ratio > 1.3 { aspectRatio = .landscape16x9 }
            else if ratio > 0.9 { aspectRatio = .square1x1 }
            else if ratio > 0.72 { aspectRatio = .portrait4x5 }
            else { aspectRatio = .portrait9x16 }
        }
        
        // 2. Sample RGB frames every 0.15s
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 144, height: 256)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        
        let step: Double = 0.15
        var frames: [RGBFrame] = []
        var t = 0.0
        let w = 24
        let h = 42
        
        while t < totalDuration {
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)
            if let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil),
               let rgba = downsampleRGBA(cgImage, w: w, h: h) {
                let stats = computeStats(rgba)
                frames.append(RGBFrame(time: t, pixels: rgba, luma: stats.luma, sat: stats.sat, warmth: stats.warmth))
            }
            t += step
        }
        
        guard frames.count >= 2 else {
            return ReelTemplate(name: title, aspectRatio: aspectRatio, slots: [ClipSlot(index: 1, duration: totalDuration, source: "end")])
        }
        
        // 3. Band-aware Cut & Split-Screen Detection
        struct RawCut {
            let time: Double
            let transition: TransitionType
            let layout: ShotLayoutMode
        }
        
        var cuts: [RawCut] = []
        let minGap = 0.35
        var lastCutTime = 0.0
        
        for i in 1..<frames.count {
            let prev = frames[i - 1]
            let curr = frames[i]
            let curT = curr.time
            guard curT - lastCutTime >= minGap, (totalDuration - curT) >= 0.30 else { continue }
            
            let fullDiff = bandDiff(prev.pixels, curr.pixels, w: w, h: h, yStart: 0, yEnd: h)
            let top3 = bandDiff(prev.pixels, curr.pixels, w: w, h: h, yStart: 0, yEnd: h / 3)
            let mid3 = bandDiff(prev.pixels, curr.pixels, w: w, h: h, yStart: h / 3, yEnd: (2 * h) / 3)
            let bot3 = bandDiff(prev.pixels, curr.pixels, w: w, h: h, yStart: (2 * h) / 3, yEnd: h)
            
            let maxBand = max(top3, max(mid3, bot3))
            let isCut = fullDiff > 24.0 || (maxBand > 28.0 && (top3 + mid3 + bot3 - maxBand) < 18.0)
            
            if isCut {
                var layout: ShotLayoutMode = .full
                if fullDiff <= 24.0 {
                    if top3 == maxBand { layout = .splitTop3 }
                    else if mid3 == maxBand { layout = .splitMid3 }
                    else { layout = .splitBot3 }
                }
                
                // Detect flash / dipBlack / dissolve around cut
                let peakLuma = max(prev.luma, curr.luma)
                let minLuma = min(prev.luma, curr.luma)
                let trans: TransitionType
                if peakLuma > 0.78 {
                    trans = .flash
                } else if minLuma < 0.12 {
                    trans = .dipBlack
                } else if fullDiff < 36.0 {
                    trans = .dissolve
                } else {
                    trans = .cut
                }
                
                cuts.append(RawCut(time: round(curT * 100) / 100, transition: trans, layout: layout))
                lastCutTime = curT
            }
        }
        
        // 4. Build Slots with per-slot Color Grade (B&W vs Color) & Motion Effect
        var slots: [ClipSlot] = []
        var start = 0.0
        var prevTrans: TransitionType = .cut
        var nextLayout: ShotLayoutMode = cuts.first?.layout ?? .full
        
        for (idx, cut) in cuts.enumerated() {
            let dur = max(0.30, round((cut.time - start) * 100) / 100)
            let slotFrames = frames.filter { $0.time >= start && $0.time < cut.time }
            let slotStats = analyzeSlot(slotFrames, duration: dur, w: w, h: h)
            
            slots.append(
                ClipSlot(
                    index: idx + 1,
                    duration: dur,
                    source: "visual",
                    transition: prevTrans,
                    effect: slotStats.effect,
                    layout: nextLayout,
                    colorGradeOverride: slotStats.isBW ? .bwClassic : nil
                )
            )
            start = cut.time
            prevTrans = cut.transition
            nextLayout = (idx + 1 < cuts.count) ? cuts[idx + 1].layout : .full
        }
        
        let tailDur = max(0.30, round((totalDuration - start) * 100) / 100)
        let tailFrames = frames.filter { $0.time >= start }
        let tailStats = analyzeSlot(tailFrames, duration: tailDur, w: w, h: h)
        slots.append(
            ClipSlot(
                index: slots.count + 1,
                duration: tailDur,
                source: "end",
                transition: prevTrans,
                effect: tailStats.effect,
                layout: .full,
                colorGradeOverride: tailStats.isBW ? .bwClassic : nil
            )
        )
        
        // 5. Global Color Grade & Adjust
        let avgLuma = frames.map(\.luma).reduce(0, +) / Double(frames.count)
        let avgSat = frames.map(\.sat).reduce(0, +) / Double(frames.count)
        let avgWarmth = frames.map(\.warmth).reduce(0, +) / Double(frames.count)
        
        let globalGrade: ColorGradePreset
        if avgSat < 0.10 { globalGrade = .bwClassic }
        else if avgWarmth > 0.08 && avgLuma >= 0.40 { globalGrade = .shaadiGold }
        else if avgLuma < 0.36 { globalGrade = .moodyCinema }
        else if avgSat > 0.36 { globalGrade = .sangeetVibrant }
        else { globalGrade = .royalFilm }
        
        let adjust = ColorAdjustSettings(
            exposure: round(((avgLuma - 0.5) * 0.4) * 100) / 100,
            contrast: 1.06,
            saturation: round((0.75 + avgSat * 1.1) * 100) / 100,
            warmth: round((avgWarmth * 1.4) * 100) / 100,
            vignette: avgLuma < 0.42 ? 0.25 : 0.0
        )
        
        // 6. Vision OCR Text Overlay Extraction on slot midpoints
        let textOverlays = await extractTextOverlays(asset: asset, generator: generator, slots: slots)
        
        return ReelTemplate(
            name: title,
            referenceURL: nil,
            aspectRatio: aspectRatio,
            colorGrade: globalGrade,
            colorAdjust: adjust,
            slots: slots,
            textOverlays: textOverlays
        )
    }
    
    private func extractTextOverlays(
        asset: AVURLAsset,
        generator: AVAssetImageGenerator,
        slots: [ClipSlot]
    ) async -> [TextOverlayItem] {
        var overlays: [TextOverlayItem] = []
        var cursor = 0.0
        var seenTexts: Set<String> = []
        
        // Sample up to 8 slots for fast OCR
        for slot in slots.prefix(8) {
            let mid = cursor + slot.duration * 0.5
            let cmTime = CMTime(seconds: mid, preferredTimescale: 600)
            if let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil) {
                let detected = await recognizeText(in: cgImage)
                for (text, midY) in detected {
                    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard clean.count >= 2, clean.count <= 32, !seenTexts.contains(clean.lowercased()) else { continue }
                    seenTexts.insert(clean.lowercased())
                    let pos: TextPosition = midY > 0.66 ? .top : (midY < 0.34 ? .bottom : .center)
                    overlays.append(
                        TextOverlayItem(
                            title: clean,
                            subtitle: "",
                            startTime: round(cursor * 10) / 10,
                            duration: max(0.8, min(3.5, slot.duration)),
                            style: .royalGold,
                            position: pos,
                            animation: .pop
                        )
                    )
                }
            }
            cursor += slot.duration
        }
        return overlays
    }
    
    private func recognizeText(in image: CGImage) async -> [(String, CGFloat)] {
        await withCheckedContinuation { cont in
            let req = VNRecognizeTextRequest { request, _ in
                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    cont.resume(returning: [])
                    return
                }
                let items: [(String, CGFloat)] = observations.compactMap { obs in
                    guard let top = obs.topCandidates(1).first, top.confidence > 0.45 else { return nil }
                    return (top.string, obs.boundingBox.midY)
                }
                cont.resume(returning: items)
            }
            req.recognitionLevel = .fast
            req.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try? handler.perform([req])
        }
    }
    
    private func analyzeSlot(_ frames: [RGBFrame], duration: Double, w: Int, h: Int) -> (isBW: Bool, effect: ClipEffectType) {
        guard !frames.isEmpty else { return (false, .none) }
        let avgSat = frames.map(\.sat).reduce(0, +) / Double(frames.count)
        let isBW = avgSat < 0.08
        
        var motionSum = 0.0
        if frames.count >= 2 {
            for i in 1..<frames.count {
                motionSum += bandDiff(frames[i - 1].pixels, frames[i].pixels, w: w, h: h, yStart: 0, yEnd: h)
            }
            motionSum /= Double(frames.count - 1)
        }
        
        let effect: ClipEffectType
        if motionSum > 18.0 && duration < 1.3 {
            effect = .beatPulse
        } else if duration >= 1.6 && motionSum < 10.0 {
            effect = .zoomIn
        } else {
            effect = .none
        }
        return (isBW, effect)
    }
    
    private func downsampleRGBA(_ image: CGImage, w: Int, h: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pixels
    }
    
    private func computeStats(_ rgba: [UInt8]) -> (luma: Double, sat: Double, warmth: Double) {
        let count = rgba.count / 4
        guard count > 0 else { return (0.5, 0.2, 0.0) }
        var sumL = 0.0, sumS = 0.0, sumW = 0.0
        for i in stride(from: 0, to: rgba.count, by: 4) {
            let r = Double(rgba[i]) / 255.0
            let g = Double(rgba[i + 1]) / 255.0
            let b = Double(rgba[i + 2]) / 255.0
            sumL += 0.299 * r + 0.587 * g + 0.114 * b
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            sumS += (maxC - minC) / max(maxC, 0.001)
            sumW += (r - b)
        }
        let n = Double(count)
        return (sumL / n, sumS / n, sumW / n)
    }
    
    private func bandDiff(_ a: [UInt8], _ b: [UInt8], w: Int, h: Int, yStart: Int, yEnd: Int) -> Double {
        let startIdx = max(0, yStart) * w * 4
        let endIdx = min(h, yEnd) * w * 4
        guard endIdx > startIdx, a.count == b.count else { return 0 }
        var sum = 0
        var count = 0
        for i in stride(from: startIdx, to: endIdx, by: 4) {
            sum += abs(Int(a[i]) - Int(b[i]))
            sum += abs(Int(a[i + 1]) - Int(b[i + 1]))
            sum += abs(Int(a[i + 2]) - Int(b[i + 2]))
            count += 3
        }
        return count > 0 ? Double(sum) / Double(count) : 0
    }
}
