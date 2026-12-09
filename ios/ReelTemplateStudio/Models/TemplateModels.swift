import Foundation

struct ClipSlot: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var index: Int
    var duration: Double
    var source: String // "visual+beat", "visual", "beat", "manual"
    
    // Project-specific runtime assignments (not persisted in saved template)
    var assignedVideoURL: URL?
    var assignedVideoDuration: Double?
    var trimStart: Double = 0.0
    var muteOriginalAudio: Bool = true
    
    enum CodingKeys: String, CodingKey {
        case id, index, duration, source
    }
}

struct ReelTemplate: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var referenceURL: String?
    var slots: [ClipSlot]
    
    var totalDuration: Double {
        slots.reduce(0) { $0 + $1.duration }
    }
    
    var clipCount: Int {
        slots.count
    }
}

enum AudioSourceMode: String, CaseIterable, Identifiable {
    case referenceVideo = "Same Reference Video"
    case customLink = "Instagram / YouTube Link"
    case localFile = "Local Audio / Video File"
    case none = "Original Clip Audio Only"
    
    var id: String { rawValue }
}

struct AnalysisResponse: Codable {
    let title: String
    let duration: Double
    let fps: Double
    let width: Int
    let height: Int
    let clip_count: Int
    let slots: [BackendSlot]
    let beat_timestamps: [Double]
    let visual_cuts: [Double]
    let source_url: String?
}

struct BackendSlot: Codable {
    let index: Int
    let start: Double
    let end: Double
    let duration: Double
    let source: String
}

enum AnalysisMode: String, CaseIterable, Identifiable {
    case hybrid = "Visual + Beats"
    case visual = "Visual Cuts Only"
    case beats = "Audio Beats Only"
    
    var id: String { rawValue }
    
    var apiValue: String {
        switch self {
        case .hybrid: return "hybrid"
        case .visual: return "visual"
        case .beats: return "beats"
        }
    }
}
