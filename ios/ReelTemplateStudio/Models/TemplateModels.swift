import CoreGraphics
import Foundation

enum ExportResolution: String, CaseIterable, Identifiable {
    case hd1080 = "HD (1080p)"
    case uhd4k = "4K (2160p)"
    
    var id: String { rawValue }
    
    var multiplier: CGFloat {
        switch self {
        case .hd1080: return 1.0
        case .uhd4k: return 2.0
        }
    }
}

enum AspectRatioOption: String, Codable, CaseIterable, Identifiable {
    case portrait9x16 = "9:16"
    case portrait4x5 = "4:5"
    case square1x1 = "1:1"
    case landscape16x9 = "16:9"
    
    var id: String { rawValue }
    
    var label: String {
        switch self {
        case .portrait9x16: return "9:16 Reel"
        case .portrait4x5: return "4:5 Feed"
        case .square1x1: return "1:1 Square"
        case .landscape16x9: return "16:9 Wide"
        }
    }
    
    var renderSize: CGSize {
        renderSize(for: .hd1080)
    }
    
    func renderSize(for resolution: ExportResolution) -> CGSize {
        let m = resolution.multiplier
        switch self {
        case .portrait9x16: return CGSize(width: 1080 * m, height: 1920 * m)
        case .portrait4x5: return CGSize(width: 1080 * m, height: 1350 * m)
        case .square1x1: return CGSize(width: 1080 * m, height: 1080 * m)
        case .landscape16x9: return CGSize(width: 1920 * m, height: 1080 * m)
        }
    }
    
    var aspectRatioValue: CGFloat {
        renderSize.width / renderSize.height
    }
}

enum ColorGradePreset: String, Codable, CaseIterable, Identifiable {
    case original = "original"
    case shaadiGold = "shaadi_gold"
    case royalFilm = "royal_film"
    case sangeetVibrant = "sangeet_vibrant"
    case pastelDream = "pastel_dream"
    case moodyCinema = "moody_cinema"
    case warmSunset = "warm_sunset"
    case tealOrange = "teal_orange"
    case bwClassic = "bw_classic"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .original: return "Original"
        case .shaadiGold: return "Shaadi Gold"
        case .royalFilm: return "Royal Film"
        case .sangeetVibrant: return "Sangeet Pop"
        case .pastelDream: return "Pastel Haldi"
        case .moodyCinema: return "Moody Baraat"
        case .warmSunset: return "Sunset"
        case .tealOrange: return "Teal & Gold"
        case .bwClassic: return "B&W Classic"
        }
    }
}

struct ColorAdjustSettings: Codable, Hashable {
    var exposure: Double = 0.0      // -0.5 ... 0.5
    var contrast: Double = 1.0      // 0.7 ... 1.5
    var saturation: Double = 1.0    // 0.0 ... 1.6
    var warmth: Double = 0.0        // -0.4 ... 0.4
    var vignette: Double = 0.0      // 0.0 ... 1.0
    
    static let `default` = ColorAdjustSettings()
}

enum TransitionType: String, Codable, CaseIterable, Identifiable {
    case cut = "cut"
    case dissolve = "dissolve"
    case flash = "flash"
    case dipBlack = "dip_black"
    case slideLeft = "slide_left"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .cut: return "Cut"
        case .dissolve: return "Dissolve"
        case .flash: return "Flash"
        case .dipBlack: return "Dip Black"
        case .slideLeft: return "Slide"
        }
    }
    
    var iconName: String {
        switch self {
        case .cut: return "scissors"
        case .dissolve: return "circle.lefthalf.filled"
        case .flash: return "bolt.fill"
        case .dipBlack: return "moon.fill"
        case .slideLeft: return "arrow.left.square"
        }
    }
}

enum ClipEffectType: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case zoomIn = "zoom_in"
    case zoomOut = "zoom_out"
    case beatPulse = "beat_pulse"
    case softGlow = "soft_glow"
    case filmGrain = "film_grain"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .none: return "None"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .beatPulse: return "Beat Pulse"
        case .softGlow: return "Dream Glow"
        case .filmGrain: return "35mm Grain"
        }
    }
}

enum TextStylePreset: String, Codable, CaseIterable, Identifiable {
    case royalGold = "Royal Gold"
    case minimalWhite = "Minimal White"
    case sangeetNeon = "Sangeet Pink"
    case lowerThird = "Lower Third"
    
    var id: String { rawValue }
}

enum TextPosition: String, Codable, CaseIterable, Identifiable {
    case top = "Top"
    case center = "Center"
    case bottom = "Bottom"
    
    var id: String { rawValue }
}

enum TextAnimation: String, Codable, CaseIterable, Identifiable {
    case fade = "Fade"
    case pop = "Pop"
    case slideUp = "Slide Up"
    
    var id: String { rawValue }
}

struct TextOverlayItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var subtitle: String = ""
    var startTime: Double = 0.0
    var duration: Double = 3.0
    var style: TextStylePreset = .royalGold
    var position: TextPosition = .bottom
    var animation: TextAnimation = .fade
}

enum ShotLayoutMode: String, Codable, CaseIterable, Identifiable {
    case full = "Full"
    case splitTop3 = "Top 1/3"
    case splitMid3 = "Mid 1/3"
    case splitBot3 = "Bot 1/3"
    case splitTop2 = "Top 1/2"
    case splitBot2 = "Bot 1/2"
    
    var id: String { rawValue }
}

struct ClipSlot: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var index: Int
    var duration: Double
    var source: String
    var transition: TransitionType = .cut
    var effect: ClipEffectType = .none
    var speed: Double = 1.0
    var layout: ShotLayoutMode = .full
    var colorGradeOverride: ColorGradePreset? = nil
    
    // Project-specific runtime assignments
    var assignedVideoURL: URL?
    var assignedAssetID: String?
    var assignedVideoDuration: Double?
    var trimStart: Double = 0.0
    var muteOriginalAudio: Bool = true
    
    enum CodingKeys: String, CodingKey {
        case id, index, duration, source, transition, effect, speed, layout, colorGradeOverride
    }
}

struct ReelTemplate: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var referenceURL: String?
    var aspectRatio: AspectRatioOption = .portrait9x16
    var colorGrade: ColorGradePreset = .original
    var filterIntensity: Double = 1.0
    var colorAdjust: ColorAdjustSettings = .default
    var showWatermark: Bool = false
    var musicVolume: Double = 1.0
    var slots: [ClipSlot]
    var textOverlays: [TextOverlayItem] = []
    
    var totalDuration: Double {
        slots.reduce(0) { $0 + ($1.duration / max(0.25, $1.speed)) }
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
    let aspect_ratio: String?
    let color_grade: String?
    let color_adjust: [String: Double]?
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
    let transition: String?
    let effect: String?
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
