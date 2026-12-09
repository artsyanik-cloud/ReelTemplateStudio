import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Photos
import QuartzCore
import UIKit

enum ExporterError: LocalizedError {
    case noClipsAssigned
    case exportSessionFailed(String)
    case photoPermissionDenied
    
    var errorDescription: String? {
        switch self {
        case .noClipsAssigned:
            return "Assign at least one video clip to a slot before exporting."
        case .exportSessionFailed(let msg):
            return msg
        case .photoPermissionDenied:
            return "Photos permission is required to save the exported reel."
        }
    }
}

final class ShaadiVideoInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing: Bool = true
    let containsTweening: Bool = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    
    let trackID: CMPersistentTrackID
    let preferredTransform: CGAffineTransform
    let renderSize: CGSize
    let effect: ClipEffectType
    let transition: TransitionType
    let layout: ShotLayoutMode
    let colorGrade: ColorGradePreset
    let filterIntensity: Double
    let colorAdjust: ColorAdjustSettings
    
    init(
        timeRange: CMTimeRange,
        trackID: CMPersistentTrackID,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize,
        effect: ClipEffectType,
        transition: TransitionType,
        layout: ShotLayoutMode,
        colorGrade: ColorGradePreset,
        filterIntensity: Double,
        colorAdjust: ColorAdjustSettings
    ) {
        self.timeRange = timeRange
        self.trackID = trackID
        self.requiredSourceTrackIDs = [NSNumber(value: trackID)]
        self.preferredTransform = preferredTransform
        self.renderSize = renderSize
        self.effect = effect
        self.transition = transition
        self.layout = layout
        self.colorGrade = colorGrade
        self.filterIntensity = filterIntensity
        self.colorAdjust = colorAdjust
    }
}

final class ShaadiVideoCompositor: NSObject, AVVideoCompositing {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var renderContext = AVVideoCompositionRenderContext()
    
    var sourcePixelBufferAttributes: [String: Any]? {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }
    
    var requiredPixelBufferAttributesForRenderContext: [String: Any] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }
    
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {
        renderContext = newRenderContext
    }
    
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let inst = request.videoCompositionInstruction as? ShaadiVideoInstruction,
              let srcBuffer = request.sourceFrame(byTrackID: inst.trackID),
              let dstBuffer = renderContext.newPixelBuffer() else {
            request.finish(with: NSError(domain: "ShaadiCompositor", code: 1))
            return
        }
        
        var image = CIImage(cvPixelBuffer: srcBuffer)
        let targetSize = inst.renderSize
        
        // 1. Apply source preferredTransform (convert UIKit top-left to CoreImage bottom-left)
        let oriented = image.transformed(by: imageOrientationTransform(for: inst.preferredTransform, extent: image.extent))
        let srcExtent = oriented.extent
        
        // 2. Aspect-fill into targetSize
        let baseScale = max(targetSize.width / max(1, srcExtent.width), targetSize.height / max(1, srcExtent.height))
        
        // Progress 0..1 within this clip
        let elapsed = CMTimeGetSeconds(CMTimeSubtract(request.compositionTime, inst.timeRange.start))
        let total = max(0.1, CMTimeGetSeconds(inst.timeRange.duration))
        let progress = min(1.0, max(0.0, elapsed / total))
        
        var effectScale: CGFloat = 1.0
        switch inst.effect {
        case .zoomIn:
            effectScale = 1.0 + 0.14 * CGFloat(progress)
        case .zoomOut:
            effectScale = 1.14 - 0.14 * CGFloat(progress)
        case .beatPulse:
            effectScale = 1.0 + 0.08 * CGFloat(exp(-progress * 5.0))
        default:
            effectScale = 1.0
        }
        
        let finalScale = baseScale * effectScale
        let scaledW = srcExtent.width * finalScale
        let scaledH = srcExtent.height * finalScale
        let tx = (targetSize.width - scaledW) / 2.0 - srcExtent.origin.x * finalScale
        let ty = (targetSize.height - scaledH) / 2.0 - srcExtent.origin.y * finalScale
        
        var xform = CGAffineTransform(scaleX: finalScale, y: finalScale)
            .concatenating(CGAffineTransform(translationX: tx, y: ty))
        
        // Slide-left entrance transition in first 0.35s
        if inst.transition == .slideLeft && elapsed < 0.35 {
            let t = 1.0 - (elapsed / 0.35)
            xform = xform.concatenating(CGAffineTransform(translationX: targetSize.width * CGFloat(t), y: 0))
        }
        
        image = oriented.transformed(by: xform).cropped(to: cropRect(for: inst.layout, in: targetSize))
        
        // 3. Apply Color Grade Preset + Manual Color Adjust
        image = applyColorPipeline(image, grade: inst.colorGrade, intensity: inst.filterIntensity, adjust: inst.colorAdjust, effect: inst.effect, size: targetSize)
        
        // 4. Transition overlays (Dissolve / Flash / Dip Black in first 0.35s)
        let transDur = min(0.35, total * 0.4)
        if elapsed < transDur {
            let alpha = CGFloat(elapsed / max(0.05, transDur))
            switch inst.transition {
            case .dissolve:
                image = image.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
                ])
            case .flash:
                let flashAmt = 1.0 - alpha
                let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: flashAmt * 0.85))
                    .cropped(to: CGRect(origin: .zero, size: targetSize))
                image = white.composited(over: image)
            case .dipBlack:
                let darkAmt = 1.0 - alpha
                let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: darkAmt * 0.95))
                    .cropped(to: CGRect(origin: .zero, size: targetSize))
                image = black.composited(over: image)
            default:
                break
            }
        }
        
        let bg = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: targetSize))
        let finalImage = image.composited(over: bg)
        
        ciContext.render(finalImage, to: dstBuffer)
        request.finish(withComposedVideoFrame: dstBuffer)
    }
    
    func cancelAllPendingVideoCompositionRequests() {}
    
    private func cropRect(for layout: ShotLayoutMode, in size: CGSize) -> CGRect {
        switch layout {
        case .full: return CGRect(origin: .zero, size: size)
        case .splitTop3: return CGRect(x: 0, y: size.height * 2 / 3, width: size.width, height: size.height / 3)
        case .splitMid3: return CGRect(x: 0, y: size.height / 3, width: size.width, height: size.height / 3)
        case .splitBot3: return CGRect(x: 0, y: 0, width: size.width, height: size.height / 3)
        case .splitTop2: return CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
        case .splitBot2: return CGRect(x: 0, y: 0, width: size.width, height: size.height / 2)
        }
    }
    
    private func imageOrientationTransform(for preferred: CGAffineTransform, extent: CGRect) -> CGAffineTransform {
        // preferredTransform is in UIKit top-left (Y-down) coordinates, while CIImage is bottom-left (Y-up).
        // Flip Y -> apply preferredTransform -> normalize origin -> flip Y back.
        let toUIKit = CGAffineTransform(translationX: 0, y: extent.height).scaledBy(x: 1, y: -1)
        let uiKitRect = extent.applying(preferred)
        let normalize = CGAffineTransform(translationX: -uiKitRect.origin.x, y: -uiKitRect.origin.y)
        let backToCI = CGAffineTransform(translationX: 0, y: uiKitRect.height).scaledBy(x: 1, y: -1)
        return toUIKit
            .concatenating(preferred)
            .concatenating(normalize)
            .concatenating(backToCI)
    }
    
    private func applyColorPipeline(
        _ input: CIImage,
        grade: ColorGradePreset,
        intensity: Double,
        adjust: ColorAdjustSettings,
        effect: ClipEffectType,
        size: CGSize
    ) -> CIImage {
        var img = input
        
        // Preset base look
        if grade != .original && intensity > 0.01 {
            var graded = img
            switch grade {
            case .original:
                break
            case .shaadiGold:
                graded = graded.applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 5200, y: 12)
                ])
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.15,
                    kCIInputContrastKey: 1.08
                ])
            case .royalFilm:
                graded = graded.applyingFilter("CIPhotoEffectTransfer")
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 1.06
                ])
            case .sangeetVibrant:
                graded = graded.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.45])
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.25,
                    kCIInputContrastKey: 1.10
                ])
            case .pastelDream:
                graded = graded.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 0.22])
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0.85,
                    kCIInputContrastKey: 0.90
                ])
            case .moodyCinema:
                graded = graded.applyingFilter("CIPhotoEffectChrome")
                graded = graded.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.15])
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 1.18,
                    kCIInputSaturationKey: 0.85
                ])
            case .warmSunset:
                graded = graded.applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 4700, y: 18)
                ])
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.20,
                    kCIInputContrastKey: 1.05
                ])
            case .tealOrange:
                graded = graded.applyingFilter("CIPhotoEffectProcess")
                graded = graded.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.18,
                    kCIInputContrastKey: 1.12
                ])
            case .bwClassic:
                graded = graded.applyingFilter("CIPhotoEffectNoir")
            }
            
            if intensity >= 0.99 {
                img = graded
            } else {
                img = graded.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(intensity))
                ]).composited(over: img)
            }
        }
        
        // Manual Color Adjust sliders
        if abs(adjust.exposure) > 0.01 {
            img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: adjust.exposure])
        }
        if abs(adjust.contrast - 1.0) > 0.01 || abs(adjust.saturation - 1.0) > 0.01 {
            img = img.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: adjust.contrast,
                kCIInputSaturationKey: adjust.saturation
            ])
        }
        if abs(adjust.warmth) > 0.01 {
            let targetTemp = 6500.0 - adjust.warmth * 3000.0
            img = img.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: targetTemp, y: 0)
            ])
        }
        if adjust.vignette > 0.02 {
            img = img.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: adjust.vignette * 1.8,
                kCIInputRadiusKey: 1.4
            ])
        }
        
        // Clip FX
        if effect == .softGlow {
            img = img.applyingFilter("CIBloom", parameters: [
                kCIInputIntensityKey: 0.55,
                kCIInputRadiusKey: 12.0
            ]).cropped(to: CGRect(origin: .zero, size: size))
        } else if effect == .filmGrain {
            if let noise = CIFilter(name: "CIRandomGenerator")?.outputImage?
                .cropped(to: CGRect(origin: .zero, size: size))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.05, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0.05, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0.05, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.14)
                ]) {
                img = noise.composited(over: img)
            }
        }
        
        return img
    }
}

final class ReelExporter {
    static let shared = ReelExporter()
    private init() {}
    
    func buildComposition(
        template: ReelTemplate,
        externalAudioURL: URL?,
        forExport: Bool = false,
        resolution: ExportResolution = .hd1080,
        fps: Int = 30
    ) async throws -> (AVMutableComposition, AVMutableVideoComposition, AVMutableAudioMix?) {
        let assigned = template.slots.filter { $0.assignedVideoURL != nil }
        guard !assigned.isEmpty else {
            throw ExporterError.noClipsAssigned
        }
        
        let renderSize = template.aspectRatio.renderSize(for: forExport ? resolution : .hd1080)
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw ExporterError.exportSessionFailed("Could not create video track.")
        }
        
        let clipAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )
        
        var instructions: [ShaadiVideoInstruction] = []
        var cursor = CMTime.zero
        
        for slot in assigned {
            guard let url = slot.assignedVideoURL else { continue }
            let asset = AVURLAsset(url: url)
            let vTracks = try await asset.loadTracks(withMediaType: .video)
            guard let srcVideo = vTracks.first else { continue }
            
            let assetDuration = try await asset.load(.duration)
            let assetSeconds = CMTimeGetSeconds(assetDuration)
            let speed = max(0.25, min(2.5, slot.speed))
            let safeStart = min(max(0, slot.trimStart), max(0, assetSeconds - 0.1))
            let sourceNeeded = min(slot.duration * speed, max(0.1, assetSeconds - safeStart))
            
            let startTime = CMTime(seconds: safeStart, preferredTimescale: 600)
            let srcDurTime = CMTime(seconds: sourceNeeded, preferredTimescale: 600)
            let timeRange = CMTimeRange(start: startTime, duration: srcDurTime)
            
            try videoTrack.insertTimeRange(timeRange, of: srcVideo, at: cursor)
            
            let targetDurSec = sourceNeeded / speed
            let targetDurTime = CMTime(seconds: targetDurSec, preferredTimescale: 600)
            if abs(speed - 1.0) > 0.01 {
                videoTrack.scaleTimeRange(CMTimeRange(start: cursor, duration: srcDurTime), toDuration: targetDurTime)
            }
            
            if !slot.muteOriginalAudio,
               let srcAudio = try await asset.loadTracks(withMediaType: .audio).first {
                try? clipAudioTrack?.insertTimeRange(timeRange, of: srcAudio, at: cursor)
                if abs(speed - 1.0) > 0.01 {
                    clipAudioTrack?.scaleTimeRange(CMTimeRange(start: cursor, duration: srcDurTime), toDuration: targetDurTime)
                }
            }
            
            let preferredTransform = try await srcVideo.load(.preferredTransform)
            let inst = ShaadiVideoInstruction(
                timeRange: CMTimeRange(start: cursor, duration: targetDurTime),
                trackID: videoTrack.trackID,
                preferredTransform: preferredTransform,
                renderSize: renderSize,
                effect: slot.effect,
                transition: slot.transition,
                layout: slot.layout,
                colorGrade: slot.colorGradeOverride ?? template.colorGrade,
                filterIntensity: template.filterIntensity,
                colorAdjust: template.colorAdjust
            )
            instructions.append(inst)
            cursor = CMTimeAdd(cursor, targetDurTime)
        }
        
        // External audio track
        if let audioURL = externalAudioURL,
           let extTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            let audioAsset = AVURLAsset(url: audioURL)
            if let srcAudio = try await audioAsset.loadTracks(withMediaType: .audio).first {
                let audioDur = try await audioAsset.load(.duration)
                let totalSec = CMTimeGetSeconds(cursor)
                let audioSec = CMTimeGetSeconds(audioDur)
                if audioSec > 0.1 {
                    let insertDur = CMTime(seconds: min(totalSec, audioSec), preferredTimescale: 600)
                    try? extTrack.insertTimeRange(
                        CMTimeRange(start: .zero, duration: insertDur),
                        of: srcAudio,
                        at: .zero
                    )
                }
            }
        }
        
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(24, fps)))
        videoComposition.customVideoCompositorClass = ShaadiVideoCompositor.self
        videoComposition.instructions = instructions
        
        // Audio mix for music volume
        var audioMix: AVMutableAudioMix? = nil
        if let extTrack = composition.tracks(withMediaType: .audio).last, externalAudioURL != nil {
            let params = AVMutableAudioMixInputParameters(track: extTrack)
            params.setVolume(Float(template.musicVolume), at: .zero)
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            audioMix = mix
        }
        
        // Motion graphics text overlays & watermark on export
        if forExport && (!template.textOverlays.isEmpty || template.showWatermark) {
            let parentLayer = CALayer()
            let videoLayer = CALayer()
            parentLayer.frame = CGRect(origin: .zero, size: renderSize)
            videoLayer.frame = CGRect(origin: .zero, size: renderSize)
            parentLayer.addSublayer(videoLayer)
            
            for overlay in template.textOverlays {
                let textLayer = buildTextLayer(overlay: overlay, renderSize: renderSize)
                parentLayer.addSublayer(textLayer)
            }
            if template.showWatermark, let logo = UIImage(named: "BrandLogo")?.cgImage {
                let wm = CALayer()
                let wmSize: CGFloat = 96
                wm.frame = CGRect(x: renderSize.width - wmSize - 32, y: renderSize.height - wmSize - 44, width: wmSize, height: wmSize)
                wm.contents = logo
                wm.opacity = 0.82
                wm.cornerRadius = 20
                wm.masksToBounds = true
                parentLayer.addSublayer(wm)
            }
            videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
                postProcessingAsVideoLayer: videoLayer,
                in: parentLayer
            )
        }
        
        return (composition, videoComposition, audioMix)
    }
    
    private func buildTextLayer(overlay: TextOverlayItem, renderSize: CGSize) -> CALayer {
        let container = CALayer()
        let boxW = renderSize.width * 0.86
        let boxH: CGFloat = 170
        let yPos: CGFloat
        switch overlay.position {
        case .top: yPos = renderSize.height * 0.76
        case .center: yPos = (renderSize.height - boxH) / 2.0
        case .bottom: yPos = renderSize.height * 0.12
        }
        container.frame = CGRect(x: (renderSize.width - boxW) / 2.0, y: yPos, width: boxW, height: boxH)
        
        if overlay.style == .lowerThird {
            container.backgroundColor = UIColor(red: 0.25, green: 0.04, blue: 0.10, alpha: 0.78).cgColor
            container.cornerRadius = 18
            container.borderWidth = 2
            container.borderColor = UIColor(red: 0.92, green: 0.74, blue: 0.36, alpha: 0.9).cgColor
        }
        
        let titleLayer = CATextLayer()
        titleLayer.string = overlay.title
        titleLayer.font = UIFont.systemFont(ofSize: 52, weight: .bold)
        titleLayer.fontSize = 52
        titleLayer.alignmentMode = .center
        titleLayer.isWrapped = true
        titleLayer.contentsScale = 2.0
        titleLayer.frame = CGRect(x: 16, y: overlay.subtitle.isEmpty ? 45 : 70, width: boxW - 32, height: 80)
        
        switch overlay.style {
        case .royalGold:
            titleLayer.foregroundColor = UIColor(red: 0.98, green: 0.84, blue: 0.48, alpha: 1.0).cgColor
        case .minimalWhite, .lowerThird:
            titleLayer.foregroundColor = UIColor.white.cgColor
        case .sangeetNeon:
            titleLayer.foregroundColor = UIColor(red: 1.0, green: 0.42, blue: 0.76, alpha: 1.0).cgColor
        }
        container.addSublayer(titleLayer)
        
        if !overlay.subtitle.isEmpty {
            let subLayer = CATextLayer()
            subLayer.string = overlay.subtitle
            subLayer.font = UIFont.systemFont(ofSize: 30, weight: .medium)
            subLayer.fontSize = 30
            subLayer.alignmentMode = .center
            subLayer.foregroundColor = UIColor.white.withAlphaComponent(0.9).cgColor
            subLayer.contentsScale = 2.0
            subLayer.frame = CGRect(x: 16, y: 20, width: boxW - 32, height: 48)
            container.addSublayer(subLayer)
        }
        
        // Visibility & animation window
        container.opacity = 0.0
        let begin = max(0.01, overlay.startTime)
        let dur = max(0.4, overlay.duration)
        
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0.0
        fadeIn.toValue = 1.0
        fadeIn.duration = 0.25
        fadeIn.beginTime = AVCoreAnimationBeginTimeAtZero + begin
        fadeIn.fillMode = .forwards
        fadeIn.isRemovedOnCompletion = false
        container.add(fadeIn, forKey: "fadeIn")
        
        let fadeOut = CABasicAnimation(keyPath: "opacity")
        fadeOut.fromValue = 1.0
        fadeOut.toValue = 0.0
        fadeOut.duration = 0.25
        fadeOut.beginTime = AVCoreAnimationBeginTimeAtZero + begin + dur - 0.25
        fadeOut.fillMode = .forwards
        fadeOut.isRemovedOnCompletion = false
        container.add(fadeOut, forKey: "fadeOut")
        
        if overlay.animation == .pop {
            let pop = CABasicAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.7
            pop.toValue = 1.0
            pop.duration = 0.28
            pop.beginTime = AVCoreAnimationBeginTimeAtZero + begin
            pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
            container.add(pop, forKey: "pop")
        } else if overlay.animation == .slideUp {
            let slide = CABasicAnimation(keyPath: "position.y")
            slide.fromValue = yPos + boxH / 2.0 - 40
            slide.toValue = yPos + boxH / 2.0
            slide.duration = 0.30
            slide.beginTime = AVCoreAnimationBeginTimeAtZero + begin
            slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
            container.add(slide, forKey: "slide")
        }
        
        return container
    }
    
    func exportMP4(
        template: ReelTemplate,
        externalAudioURL: URL?,
        resolution: ExportResolution = .hd1080,
        fps: Int = 30
    ) async throws -> URL {
        let (composition, videoComposition, audioMix) = try await buildComposition(
            template: template,
            externalAudioURL: externalAudioURL,
            forExport: true,
            resolution: resolution,
            fps: fps
        )
        
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SG_reelMaker_\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: outURL.path) {
            try FileManager.default.removeItem(at: outURL)
        }
        
        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw ExporterError.exportSessionFailed("Failed to initialize AVAssetExportSession.")
        }
        session.outputURL = outURL
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true
        
        await session.export()
        
        if session.status != .completed {
            throw ExporterError.exportSessionFailed(session.error?.localizedDescription ?? "Export failed.")
        }
        return outURL
    }
    
    func saveToPhotos(videoURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExporterError.photoPermissionDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)
        }
    }
}
