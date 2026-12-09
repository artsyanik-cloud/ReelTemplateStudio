import AVFoundation
import Photos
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

final class ReelExporter {
    static let shared = ReelExporter()
    private init() {}
    
    let renderSize = CGSize(width: 1080, height: 1920)
    
    func buildComposition(
        slots: [ClipSlot],
        externalAudioURL: URL?
    ) async throws -> (AVMutableComposition, AVMutableVideoComposition) {
        let assigned = slots.filter { $0.assignedVideoURL != nil }
        guard !assigned.isEmpty else {
            throw ExporterError.noClipsAssigned
        }
        
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw ExporterError.exportSessionFailed("Could not create video composition track.")
        }
        
        let clipAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )
        
        var instructions: [AVMutableVideoCompositionInstruction] = []
        var cursor = CMTime.zero
        
        for slot in assigned {
            guard let url = slot.assignedVideoURL else { continue }
            let asset = AVURLAsset(url: url)
            let vTracks = try await asset.loadTracks(withMediaType: .video)
            guard let srcVideo = vTracks.first else { continue }
            
            let assetDuration = try await asset.load(.duration)
            let assetSeconds = CMTimeGetSeconds(assetDuration)
            let safeStart = min(max(0, slot.trimStart), max(0, assetSeconds - 0.1))
            let usableDur = min(slot.duration, max(0.1, assetSeconds - safeStart))
            
            let startTime = CMTime(seconds: safeStart, preferredTimescale: 600)
            let durTime = CMTime(seconds: usableDur, preferredTimescale: 600)
            let timeRange = CMTimeRange(start: startTime, duration: durTime)
            
            try videoTrack.insertTimeRange(timeRange, of: srcVideo, at: cursor)
            
            if !slot.muteOriginalAudio,
               let srcAudio = try await asset.loadTracks(withMediaType: .audio).first {
                try? clipAudioTrack?.insertTimeRange(timeRange, of: srcAudio, at: cursor)
            }
            
            // Compute 9:16 aspect-fill transform
            let naturalSize = try await srcVideo.load(.naturalSize)
            let preferredTransform = try await srcVideo.load(.preferredTransform)
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
            let orientedSize = CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))
            
            let scaleX = renderSize.width / max(1, orientedSize.width)
            let scaleY = renderSize.height / max(1, orientedSize.height)
            let scale = max(scaleX, scaleY)
            
            let scaledW = orientedSize.width * scale
            let scaledH = orientedSize.height * scale
            let tx = (renderSize.width - scaledW) / 2.0
            let ty = (renderSize.height - scaledH) / 2.0
            
            // Normalize origin after preferredTransform
            let normalize = CGAffineTransform(translationX: -transformedRect.minX, y: -transformedRect.minY)
            let finalTransform = preferredTransform
                .concatenating(normalize)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: tx, y: ty))
            
            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
            layerInstruction.setTransform(finalTransform, at: cursor)
            
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: cursor, duration: durTime)
            instruction.layerInstructions = [layerInstruction]
            instructions.append(instruction)
            
            cursor = CMTimeAdd(cursor, durTime)
        }
        
        // Attach external audio track (from reference video, IG/YT link, or local file)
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
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        videoComposition.instructions = instructions
        
        return (composition, videoComposition)
    }
    
    func exportMP4(
        slots: [ClipSlot],
        externalAudioURL: URL?
    ) async throws -> URL {
        let (composition, videoComposition) = try await buildComposition(
            slots: slots,
            externalAudioURL: externalAudioURL
        )
        
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReelExport_\(UUID().uuidString).mp4")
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
