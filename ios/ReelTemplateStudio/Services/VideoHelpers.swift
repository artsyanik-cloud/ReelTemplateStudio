import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

struct MovieTransferable: Transferable {
    let url: URL
    
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("clip_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: copy.path) {
                try FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

enum VideoHelpers {
    static func getDuration(of url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        guard let dur = try? await asset.load(.duration) else { return 0 }
        return max(0, CMTimeGetSeconds(dur))
    }
    
    static func generateThumbnail(for url: URL, at seconds: Double = 0.0) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 426)
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        return await withCheckedContinuation { cont in
            gen.generateCGImageAsynchronously(for: time) { cgImg, _, _ in
                if let cgImg {
                    cont.resume(returning: UIImage(cgImage: cgImg))
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
