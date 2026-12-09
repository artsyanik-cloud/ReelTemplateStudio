import AVFoundation
import CoreImage
import UIKit

final class OnDeviceAnalyzer {
    static let shared = OnDeviceAnalyzer()
    private init() {}
    
    /// Analyzes a local reference video on-device by sampling frames and detecting visual scene cuts.
    func analyzeLocalVideo(url: URL, title: String = "Local Reference") async throws -> ReelTemplate {
        let asset = AVURLAsset(url: url)
        let durationCM = try await asset.load(.duration)
        let totalDuration = CMTimeGetSeconds(durationCM)
        guard totalDuration > 0.4 else {
            throw NSError(domain: "OnDeviceAnalyzer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Video is too short to analyze."])
        }
        
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 96, height: 170)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
        
        let step: Double = 0.20
        var sampleTimes: [Double] = []
        var t = 0.0
        while t < totalDuration {
            sampleTimes.append(t)
            t += step
        }
        
        var prevPixels: [UInt8]?
        var cuts: [Double] = []
        let minGap = 0.35
        var lastCut = 0.0
        
        for time in sampleTimes {
            let cmTime = CMTime(seconds: time, preferredTimescale: 600)
            guard let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil),
                  let bytes = downsampleGrayscale(cgImage) else {
                continue
            }
            if let prev = prevPixels, time - lastCut >= minGap, (totalDuration - time) >= minGap {
                let diff = meanAbsoluteDifference(prev, bytes)
                if diff > 28.0 { // scene cut threshold on 0..255 scale
                    cuts.append(round(time * 100) / 100)
                    lastCut = time
                }
            }
            prevPixels = bytes
        }
        
        var slots: [ClipSlot] = []
        var start = 0.0
        for (idx, cut) in cuts.enumerated() {
            let dur = max(0.30, round((cut - start) * 100) / 100)
            slots.append(ClipSlot(index: idx + 1, duration: dur, source: "visual"))
            start = cut
        }
        let tailDur = max(0.30, round((totalDuration - start) * 100) / 100)
        slots.append(ClipSlot(index: slots.count + 1, duration: tailDur, source: "end"))
        
        return ReelTemplate(name: title, referenceURL: nil, slots: slots)
    }
    
    private func downsampleGrayscale(_ image: CGImage) -> [UInt8]? {
        let w = 24
        let h = 42
        var pixels = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pixels
    }
    
    private func meanAbsoluteDifference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var sum = 0
        for i in 0..<a.count {
            sum += abs(Int(a[i]) - Int(b[i]))
        }
        return Double(sum) / Double(a.count)
    }
}
