import AVKit
import PhotosUI
import SwiftUI

enum VNToolTab: String, CaseIterable, Identifiable {
    case template = "Template"
    case filter = "Filter"
    case adjust = "Adjust"
    case speed = "Speed"
    case trim = "Trim"
    case fx = "FX"
    case transition = "Transition"
    case text = "Text"
    case volume = "Volume"
    case watermark = "Logo"
    case ratio = "Ratio"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .template: return "square.grid.2x2"
        case .filter: return "camera.filters"
        case .adjust: return "slider.horizontal.3"
        case .speed: return "speedometer"
        case .trim: return "scissors"
        case .fx: return "sparkles"
        case .transition: return "arrow.left.arrow.right.square"
        case .text: return "textformat"
        case .volume: return "speaker.wave.2"
        case .watermark: return "seal"
        case .ratio: return "aspectratio"
        }
    }
}

struct ProjectEditorView: View {
    @State var template: ReelTemplate
    let localReferenceVideoURL: URL?
    
    @ObservedObject private var store = TemplateStore.shared
    
    // Collapsed by default like VN for a clean uncluttered workspace
    @State private var activeTool: VNToolTab? = nil
    @State private var selectedSlotID: UUID?
    @State private var batchPickerItems: [PhotosPickerItem] = []
    @State private var showBatchClipPicker = false
    @State private var batchStartSlotIndex: Int? = nil
    @State private var singlePickerItem: PhotosPickerItem?
    @State private var showSingleClipPicker = false
    @State private var isLoadingClips = false
    @State private var thumbnails: [UUID: UIImage] = [:]
    
    @State private var audioMode: AudioSourceMode = .none
    @State private var customAudioLink: String = ""
    @State private var resolvedAudioURL: URL?
    @State private var resolvedAudioLabel: String = "Tap to add music / IG / YT audio"
    @State private var showAudioSheet = false
    
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var isRebuildingPlayer = false
    @State private var rebuildTask: Task<Void, Never>?
    
    @State private var isExporting = false
    @State private var showExportSheet = false
    @State private var exportResolution: ExportResolution = .hd1080
    @State private var exportFPS: Int = 30
    @State private var exportedURL: URL?
    @State private var statusBanner: String?
    @State private var errorMessage: String?
    @State private var templateSaved = false
    
    var body: some View {
        VStack(spacing: 0) {
            // 1. Clean VN Preview Stage
            previewCanvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 10)
                .padding(.top, 4)
            
            // 2. Thin VN Transport Bar
            transportBar
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            
            if let statusBanner {
                Text(statusBanner)
                    .font(.caption2.bold())
                    .foregroundStyle(.green)
                    .padding(.bottom, 4)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption2.bold())
                    .foregroundStyle(.red)
                    .padding(.bottom, 4)
            }
            
            // 3. VN Multi-Track Timeline (always clean & visible)
            vnTimeline
                .padding(.vertical, 8)
                .background(Color(red: 0.08, green: 0.08, blue: 0.10))
            
            // 4. Collapsible VN Tool Drawer (only shown when a tool is tapped)
            if let tool = activeTool {
                VStack(spacing: 0) {
                    HStack {
                        Text(tool.rawValue)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                activeTool = nil
                            }
                        } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color(red: 0.0, green: 0.76, blue: 1.0))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.14, green: 0.14, blue: 0.16))
                    
                    ScrollView {
                        toolDrawerContent(for: tool)
                            .padding(12)
                    }
                    .frame(height: 175)
                    .background(Color(red: 0.11, green: 0.11, blue: 0.13))
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            
            // 5. Single-Row VN Bottom Action Dock
            vnBottomDock
        }
        .background(Color(red: 0.04, green: 0.04, blue: 0.06).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Menu {
                    ForEach(AspectRatioOption.allCases) { r in
                        Button(r.label) { template.aspectRatio = r }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(template.aspectRatio.rawValue)
                            .font(.caption.bold())
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.12))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    store.saveTemplate(template)
                    templateSaved = true
                    statusBanner = "Template saved!"
                } label: {
                    Image(systemName: templateSaved ? "bookmark.fill" : "bookmark")
                }
                
                Button {
                    showExportSheet = true
                } label: {
                    if isExporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Export")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.0, green: 0.76, blue: 1.0))
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }
                }
                .disabled(isExporting || !hasAssignedClips)
            }
        }
        .sheet(isPresented: $showAudioSheet) {
            AudioPickerSheet(
                referenceURL: template.referenceURL,
                localReferenceVideoURL: localReferenceVideoURL,
                selectedMode: $audioMode,
                customAudioLink: $customAudioLink,
                resolvedAudioURL: $resolvedAudioURL,
                resolvedAudioLabel: $resolvedAudioLabel
            )
        }
        .photosPicker(isPresented: $showSingleClipPicker, selection: $singlePickerItem, matching: .videos)
        .photosPicker(isPresented: $showBatchClipPicker, selection: $batchPickerItems, maxSelectionCount: 30, matching: .videos)
        .sheet(isPresented: $showExportSheet) {
            NavigationStack {
                Form {
                    Section("Resolution") {
                        Picker("Resolution", selection: $exportResolution) {
                            ForEach(ExportResolution.allCases) { res in
                                Text(res.rawValue).tag(res)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("Frame Rate (FPS)") {
                        Picker("FPS", selection: $exportFPS) {
                            ForEach([25, 30, 50, 60], id: \.self) { f in
                                Text("\(f) fps").tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("Output") {
                        let sz = template.aspectRatio.renderSize(for: exportResolution)
                        Text("\(Int(sz.width)) × \(Int(sz.height)) • \(exportFPS) fps • MP4")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            showExportSheet = false
                            Task { await exportReel() }
                        } label: {
                            Label("Export & Save to Photos", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .navigationTitle("Export Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showExportSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .onAppear {
            if selectedSlotID == nil {
                selectedSlotID = template.slots.first?.id
            }
            if resolvedAudioURL == nil && (template.referenceURL != nil || localReferenceVideoURL != nil) {
                showAudioSheet = true
            }
            if hasAssignedClips {
                schedulePlayerRebuild()
            }
        }
        .onChange(of: batchPickerItems) { items in
            guard !items.isEmpty else { return }
            Task { await fillSlots(with: items) }
        }
        .onChange(of: singlePickerItem) { item in
            guard let item, let selID = selectedSlotID else { return }
            Task { await assignSingleClip(item, to: selID) }
        }
        .onChange(of: resolvedAudioURL) { _ in
            if hasAssignedClips { schedulePlayerRebuild() }
        }
    }
    
    // MARK: - 60fps Live Preview Canvas
    private var previewCanvas: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
                    .brightness(liveBrightness)
                    .contrast(liveContrast)
                    .saturation(liveSaturation)
                    .overlay(liveColorTint.allowsHitTesting(false))
            } else {
                VStack(spacing: 8) {
                    Image("BrandLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .opacity(0.9)
                    Text("Tap + on timeline to add clips")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            // Live Vignette overlay
            if template.colorAdjust.vignette > 0.02 {
                RadialGradient(
                    colors: [.clear, .black.opacity(template.colorAdjust.vignette * 0.75)],
                    center: .center,
                    startRadius: 60,
                    endRadius: 220
                )
                .allowsHitTesting(false)
            }
            
            // Live ShaadiGatha Watermark
            if template.showWatermark {
                VStack {
                    HStack {
                        Spacer()
                        Image("BrandLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .opacity(0.85)
                    }
                    Spacer()
                }
                .padding(10)
                .allowsHitTesting(false)
            }
            
            // Live Motion Graphics Text Overlay
            if let firstText = template.textOverlays.first {
                VStack {
                    if firstText.position == .top { textOverlayPreview(firstText); Spacer() }
                    else if firstText.position == .center { Spacer(); textOverlayPreview(firstText); Spacer() }
                    else { Spacer(); textOverlayPreview(firstText) }
                }
                .padding(12)
                .allowsHitTesting(false)
            }
        }
        .aspectRatio(template.aspectRatio.aspectRatioValue, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }
    
    // Instant 60fps preview approximations for sliders & presets
    private var liveBrightness: Double {
        var b = template.colorAdjust.exposure * 0.35
        let fi = template.filterIntensity
        if template.colorGrade == .pastelDream { b += 0.06 * fi }
        if template.colorGrade == .moodyCinema { b -= 0.05 * fi }
        return b
    }
    
    private var liveContrast: Double {
        var c = template.colorAdjust.contrast
        let fi = template.filterIntensity
        if template.colorGrade == .moodyCinema { c *= (1.0 + 0.12 * fi) }
        if template.colorGrade == .shaadiGold { c *= (1.0 + 0.06 * fi) }
        return c
    }
    
    private var liveSaturation: Double {
        let fi = template.filterIntensity
        if template.colorGrade == .bwClassic { return max(0.0, template.colorAdjust.saturation * (1.0 - fi)) }
        var s = template.colorAdjust.saturation
        if template.colorGrade == .sangeetVibrant { s *= (1.0 + 0.25 * fi) }
        if template.colorGrade == .pastelDream { s *= (1.0 - 0.15 * fi) }
        return s
    }
    
    private var liveColorTint: Color {
        let fi = template.filterIntensity
        if (template.colorGrade == .shaadiGold || template.colorGrade == .warmSunset) && fi > 0.01 {
            return Color.orange.opacity((0.08 + max(0, template.colorAdjust.warmth) * 0.2) * fi)
        }
        if template.colorAdjust.warmth > 0.05 {
            return Color.orange.opacity(template.colorAdjust.warmth * 0.2)
        }
        if template.colorGrade == .tealOrange && fi > 0.01 {
            return Color.cyan.opacity(0.06 * fi)
        }
        if template.colorAdjust.warmth < -0.05 {
            return Color.blue.opacity(abs(template.colorAdjust.warmth) * 0.2)
        }
        return .clear
    }
    
    @ViewBuilder
    private func textOverlayPreview(_ item: TextOverlayItem) -> some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.caption.bold())
                .foregroundStyle(item.style == .royalGold ? Color(red: 0.96, green: 0.82, blue: 0.50) : (item.style == .sangeetNeon ? .pink : .white))
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(item.style == .lowerThird ? Color(red: 0.25, green: 0.04, blue: 0.10).opacity(0.8) : Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
    
    // MARK: - Thin VN Transport Bar
    private var transportBar: some View {
        HStack {
            Text("\(template.clipCount) clips • \(String(format: "%.1fs", template.totalDuration))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            
            Spacer()
            
            Button {
                togglePlay()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
            }
            .disabled(!hasAssignedClips)
            
            Spacer()
            
            HStack(spacing: 12) {
                if isLoadingClips {
                    ProgressView().controlSize(.mini)
                    Text("Loading clips...")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if isRebuildingPlayer {
                    ProgressView().controlSize(.mini)
                }
                if let idx = selectedSlotIndex, template.slots[idx].assignedVideoURL != nil {
                    Button {
                        showSingleClipPicker = true
                    } label: {
                        Label("Switch", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                }
                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption.bold())
                            .foregroundStyle(Color(red: 0.0, green: 0.76, blue: 1.0))
                    }
                }
            }
        }
    }
    
    // MARK: - Clean VN Multi-Track Timeline
    private var vnTimeline: some View {
        ZStack {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    // Track 1: Text / Motion Graphics
                    HStack(spacing: 6) {
                        Image(systemName: "textformat")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 20)
                            .foregroundStyle(.orange)
                        
                        if template.textOverlays.isEmpty {
                            Button {
                                withAnimation { activeTool = .text }
                            } label: {
                                Text("Tap to add subtitle / title")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.06))
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                        } else {
                            ForEach(template.textOverlays) { overlay in
                                Button {
                                    withAnimation { activeTool = .text }
                                } label: {
                                    Text(overlay.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.orange.opacity(0.28))
                                        .foregroundStyle(.orange)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                            }
                        }
                    }
                    
                    // Track 2: Music / Audio
                    HStack(spacing: 6) {
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 20)
                            .foregroundStyle(Color(red: 0.0, green: 0.76, blue: 1.0))
                        
                        Button {
                            showAudioSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "waveform")
                                Text(resolvedAudioLabel)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color(red: 0.0, green: 0.76, blue: 1.0).opacity(0.20))
                            .foregroundStyle(Color(red: 0.0, green: 0.76, blue: 1.0))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    
                    // Track 3: Main Video Filmstrip + Transitions
                    HStack(spacing: 3) {
                        Image(systemName: "film")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 20)
                            .foregroundStyle(.pink)
                        
                        ForEach(Array(template.slots.enumerated()), id: \.element.id) { idx, slot in
                            let isSelected = slot.id == selectedSlotID
                            let uses = usageCount(for: slot)
                            Button {
                                selectedSlotID = slot.id
                                if slot.assignedVideoURL == nil {
                                    batchStartSlotIndex = idx
                                    showBatchClipPicker = true
                                } else {
                                    seekToSlot(at: idx)
                                }
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    if let img = thumbnails[slot.id] {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: max(52, CGFloat(slot.duration) * 32), height: 46)
                                            .clipped()
                                    } else {
                                        Rectangle()
                                            .fill(isSelected ? Color.yellow.opacity(0.22) : Color.white.opacity(0.10))
                                            .frame(width: max(52, CGFloat(slot.duration) * 32), height: 46)
                                            .overlay(
                                                Image(systemName: "plus")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(isSelected ? .yellow : .secondary)
                                            )
                                    }
                                    
                                    if uses > 1 {
                                        VStack {
                                            HStack {
                                                Spacer()
                                                Text("×\(uses)")
                                                    .font(.system(size: 9, weight: .heavy))
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1)
                                                    .background(Color.yellow)
                                                    .foregroundStyle(.black)
                                                    .clipShape(Capsule())
                                            }
                                            Spacer()
                                        }
                                        .padding(2)
                                    }
                                    
                                    Text("\(String(format: "%.1fs", slot.duration))")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.black.opacity(0.75))
                                        .foregroundStyle(.white)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(isSelected ? Color.yellow : .clear, lineWidth: 2.5)
                                )
                            }
                            .contextMenu {
                                Button {
                                    selectedSlotID = slot.id
                                    showSingleClipPicker = true
                                } label: {
                                    Label("Switch / Replace Clip", systemImage: "arrow.triangle.2.circlepath")
                                }
                                if idx > 0 {
                                    Button {
                                        swapClips(idx, idx - 1)
                                    } label: {
                                        Label("Move Left", systemImage: "arrow.left")
                                    }
                                }
                                if idx < template.slots.count - 1 {
                                    Button {
                                        swapClips(idx, idx + 1)
                                    } label: {
                                        Label("Move Right", systemImage: "arrow.right")
                                    }
                                }
                            }
                            
                            if idx < template.slots.count - 1 {
                                Button {
                                    selectedSlotID = template.slots[idx + 1].id
                                    withAnimation { activeTool = .transition }
                                } label: {
                                    Image(systemName: template.slots[idx + 1].transition == .cut ? "plus" : template.slots[idx + 1].transition.iconName)
                                        .font(.system(size: 9, weight: .bold))
                                        .frame(width: 18, height: 18)
                                        .background(Color.white)
                                        .foregroundStyle(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                            }
                        }
                        
                        PhotosPicker(
                            selection: $batchPickerItems,
                            maxSelectionCount: 20,
                            matching: .videos
                        ) {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 34, height: 46)
                                .background(Color.white.opacity(0.14))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }
    
    // MARK: - Collapsible VN Tool Drawer
    @ViewBuilder
    private func toolDrawerContent(for tool: VNToolTab) -> some View {
        switch tool {
        case .template:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Template Name", text: $template.name)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        store.saveTemplate(template)
                        templateSaved = true
                        statusBanner = "Saved to Templates!"
                    }
                    .buttonStyle(.borderedProminent)
                }
                PhotosPicker(
                    selection: $batchPickerItems,
                    maxSelectionCount: max(1, template.slots.count),
                    matching: .videos
                ) {
                    Label("Quick-Fill Clips from Photos", systemImage: "photo.stack")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                
                HStack {
                    Button("+ Add Slot") { addSlot() }
                        .buttonStyle(.bordered)
                    if let idx = selectedSlotIndex {
                        Button("Duplicate") { duplicateSlot(at: idx) }
                            .buttonStyle(.bordered)
                        Button("Delete", role: .destructive) { deleteSlot(id: template.slots[idx].id) }
                            .buttonStyle(.bordered)
                    }
                }
                .font(.caption)
            }
            
        case .filter:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        template.colorGrade = .original
                        template.filterIntensity = 1.0
                        template.colorAdjust = .default
                        for i in template.slots.indices {
                            template.slots[i].colorGradeOverride = nil
                        }
                        statusBanner = "Reset to original clip colors!"
                    } label: {
                        Label("Reset Color Tone", systemImage: "arrow.counterclockwise")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    
                    Spacer()
                    
                    Text("Intensity: \(Int(template.filterIntensity * 100))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                
                if template.colorGrade != .original {
                    Slider(value: $template.filterIntensity, in: 0.0...1.0)
                }
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ColorGradePreset.allCases) { preset in
                            Button {
                                template.colorGrade = preset
                            } label: {
                                VStack(spacing: 5) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(template.colorGrade == preset ? Color(red: 0.0, green: 0.76, blue: 1.0) : Color.white.opacity(0.12))
                                        .frame(width: 64, height: 48)
                                        .overlay(
                                            Image(systemName: "camera.filters")
                                                .foregroundStyle(template.colorGrade == preset ? .black : .white)
                                        )
                                    Text(preset.displayName)
                                        .font(.caption2)
                                        .foregroundStyle(template.colorGrade == preset ? Color(red: 0.0, green: 0.76, blue: 1.0) : .secondary)
                                }
                            }
                        }
                    }
                }
            }
            
        case .adjust:
            VStack(spacing: 6) {
                HStack {
                    Spacer()
                    Button("Reset") { template.colorAdjust = .default }
                        .font(.caption)
                }
                adjustSlider("Exposure", value: $template.colorAdjust.exposure, range: -0.5...0.5)
                adjustSlider("Contrast", value: $template.colorAdjust.contrast, range: 0.7...1.5)
                adjustSlider("Saturation", value: $template.colorAdjust.saturation, range: 0.0...1.6)
                adjustSlider("Warmth", value: $template.colorAdjust.warmth, range: -0.4...0.4)
                adjustSlider("Vignette", value: $template.colorAdjust.vignette, range: 0.0...1.0)
            }
            
        case .speed:
            if let idx = selectedSlotIndex {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Clip \(template.slots[idx].index) Speed: \(String(format: "%.2fx", template.slots[idx].speed))")
                        .font(.caption.bold())
                    HStack(spacing: 8) {
                        ForEach([0.5, 0.75, 1.0, 1.5, 2.0], id: \.self) { spd in
                            Button {
                                template.slots[idx].speed = spd
                                schedulePlayerRebuild()
                            } label: {
                                Text("\(String(format: "%g", spd))x")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(abs(template.slots[idx].speed - spd) < 0.01 ? Color(red: 0.0, green: 0.76, blue: 1.0) : Color.white.opacity(0.1))
                                    .foregroundStyle(abs(template.slots[idx].speed - spd) < 0.01 ? .black : .white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            
        case .trim:
            if let idx = selectedSlotIndex {
                let slot = template.slots[idx]
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        PhotosPicker(selection: $singlePickerItem, matching: .videos) {
                            Label(slot.assignedVideoURL == nil ? "Pick Clip" : "Switch Clip", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        
                        Button("Split") { splitSlot(id: slot.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        
                        if idx > 0 {
                            Button { swapClips(idx, idx - 1) } label: { Image(systemName: "arrow.left") }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        if idx < template.slots.count - 1 {
                            Button { swapClips(idx, idx + 1) } label: { Image(systemName: "arrow.right") }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    
                    Stepper("Length: \(String(format: "%.2fs", slot.duration))", value: Binding(
                        get: { template.slots[idx].duration },
                        set: {
                            template.slots[idx].duration = $0
                            schedulePlayerRebuild()
                        }
                    ), in: 0.30...30.0, step: 0.10)
                    .font(.caption)
                    
                    HStack {
                        Text("Shot Layout:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Picker("Layout", selection: $template.slots[idx].layout) {
                            ForEach(ShotLayoutMode.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .font(.caption2)
                    }
                    
                    if let totalDur = slot.assignedVideoDuration {
                        let maxStart = max(0.0, totalDur - slot.duration)
                        if maxStart > 0.05 {
                            Slider(value: Binding(
                                get: { template.slots[idx].trimStart },
                                set: {
                                    template.slots[idx].trimStart = $0
                                    schedulePlayerRebuild()
                                }
                            ), in: 0...maxStart)
                            Text("Trim Start: \(String(format: "%.2fs", slot.trimStart)) / \(String(format: "%.2fs", totalDur))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            
        case .fx:
            if let idx = selectedSlotIndex {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ClipEffectType.allCases) { fx in
                            Button {
                                template.slots[idx].effect = fx
                            } label: {
                                Text(fx.displayName)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(template.slots[idx].effect == fx ? Color(red: 0.0, green: 0.76, blue: 1.0) : Color.white.opacity(0.1))
                                    .foregroundStyle(template.slots[idx].effect == fx ? .black : .white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            
        case .transition:
            if let idx = selectedSlotIndex {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(TransitionType.allCases) { tr in
                            Button {
                                template.slots[idx].transition = tr
                            } label: {
                                Label(tr.displayName, systemImage: tr.iconName)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(template.slots[idx].transition == tr ? Color.purple : Color.white.opacity(0.1))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            
        case .text:
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    template.textOverlays.append(TextOverlayItem(title: "ShaadiGatha", subtitle: "Forever Begins"))
                } label: {
                    Label("Add Title / Motion Graphic", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                
                ForEach($template.textOverlays) { $overlay in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField("Title", text: $overlay.title).textFieldStyle(.roundedBorder)
                            TextField("Subtitle", text: $overlay.subtitle).textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                template.textOverlays.removeAll { $0.id == overlay.id }
                            } label: { Image(systemName: "trash") }
                        }
                        HStack {
                            Picker("Style", selection: $overlay.style) {
                                ForEach(TextStylePreset.allCases) { s in Text(s.rawValue).tag(s) }
                            }
                            Picker("Pos", selection: $overlay.position) {
                                ForEach(TextPosition.allCases) { p in Text(p.rawValue).tag(p) }
                            }
                            Picker("Anim", selection: Binding(
                                get: { overlay.animation },
                                set: { overlay.animation = $0 }
                            )) {
                                ForEach(TextAnimation.allCases) { a in Text(a.rawValue).tag(a) }
                            }
                        }
                        .font(.caption)
                    }
                    .padding(8)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            
        case .volume:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Music Volume")
                        .font(.caption)
                    Slider(value: $template.musicVolume, in: 0...1.5)
                    Text("\(Int(template.musicVolume * 100))%")
                        .font(.caption2.monospacedDigit())
                }
                if let idx = selectedSlotIndex {
                    Toggle("Mute Clip \(template.slots[idx].index) Original Audio", isOn: Binding(
                        get: { template.slots[idx].muteOriginalAudio },
                        set: {
                            template.slots[idx].muteOriginalAudio = $0
                            schedulePlayerRebuild()
                        }
                    ))
                    .font(.caption)
                }
                Button("Change Audio (Reference / IG / YT Link)") {
                    showAudioSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            
        case .watermark:
            Toggle("Show SHAADI गाथा Corner Logo on Reel", isOn: $template.showWatermark)
                .font(.subheadline)
            
        case .ratio:
            HStack(spacing: 8) {
                ForEach(AspectRatioOption.allCases) { r in
                    Button {
                        template.aspectRatio = r
                    } label: {
                        Text(r.label)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(template.aspectRatio == r ? Color(red: 0.0, green: 0.76, blue: 1.0) : Color.white.opacity(0.1))
                            .foregroundStyle(template.aspectRatio == r ? .black : .white)
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }
    
    private func adjustSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
                .font(.caption2)
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption2.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
        }
    }
    
    // MARK: - Single-Row VN Bottom Dock
    private var vnBottomDock: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(VNToolTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            activeTool = (activeTool == tab) ? nil : tab
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 16, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(activeTool == tab ? Color(red: 0.0, green: 0.76, blue: 1.0) : .white.opacity(0.75))
                        .frame(minWidth: 42)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(red: 0.06, green: 0.06, blue: 0.08))
    }
    
    // MARK: - Helpers
    private var selectedSlotIndex: Int? {
        guard let id = selectedSlotID else { return template.slots.indices.first }
        return template.slots.firstIndex(where: { $0.id == id })
    }
    
    private var hasAssignedClips: Bool {
        template.slots.contains { $0.assignedVideoURL != nil }
    }
    
    private func togglePlay() {
        guard let player else {
            schedulePlayerRebuild()
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }
    
    private func usageCount(for slot: ClipSlot) -> Int {
        guard slot.assignedVideoURL != nil else { return 0 }
        if let aid = slot.assignedAssetID {
            return template.slots.filter { $0.assignedAssetID == aid }.count
        }
        if let dur = slot.assignedVideoDuration {
            return template.slots.filter { $0.assignedVideoURL != nil && $0.assignedVideoDuration == dur }.count
        }
        return 1
    }
    
    private func seekToSlot(at index: Int) {
        guard let player else {
            schedulePlayerRebuild()
            return
        }
        var t = 0.0
        for i in 0..<index {
            if template.slots[i].assignedVideoURL != nil {
                t += template.slots[i].duration / max(0.25, template.slots[i].speed)
            }
        }
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        isPlaying = true
    }
    
    private func schedulePlayerRebuild() {
        rebuildTask?.cancel()
        rebuildTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000) // 180ms debounce
            guard !Task.isCancelled, hasAssignedClips else { return }
            isRebuildingPlayer = true
            do {
                let (comp, videoComp, audioMix) = try await ReelExporter.shared.buildComposition(
                    template: template,
                    externalAudioURL: resolvedAudioURL,
                    forExport: false
                )
                let item = AVPlayerItem(asset: comp)
                item.videoComposition = videoComp
                item.audioMix = audioMix
                let newPlayer = AVPlayer(playerItem: item)
                player = newPlayer
                newPlayer.play()
                isPlaying = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isRebuildingPlayer = false
        }
    }
    
    private func swapClips(_ a: Int, _ b: Int) {
        guard template.slots.indices.contains(a), template.slots.indices.contains(b) else { return }
        let urlA = template.slots[a].assignedVideoURL
        let idA = template.slots[a].assignedAssetID
        let durA = template.slots[a].assignedVideoDuration
        let trimA = template.slots[a].trimStart
        let thumbA = thumbnails[template.slots[a].id]
        
        template.slots[a].assignedVideoURL = template.slots[b].assignedVideoURL
        template.slots[a].assignedAssetID = template.slots[b].assignedAssetID
        template.slots[a].assignedVideoDuration = template.slots[b].assignedVideoDuration
        template.slots[a].trimStart = template.slots[b].trimStart
        thumbnails[template.slots[a].id] = thumbnails[template.slots[b].id]
        
        template.slots[b].assignedVideoURL = urlA
        template.slots[b].assignedAssetID = idA
        template.slots[b].assignedVideoDuration = durA
        template.slots[b].trimStart = trimA
        thumbnails[template.slots[b].id] = thumbA
        
        selectedSlotID = template.slots[b].id
        if hasAssignedClips {
            schedulePlayerRebuild()
        }
    }
    
    private func fillSlots(with items: [PhotosPickerItem]) async {
        isLoadingClips = true
        errorMessage = nil
        var slotIdx = batchStartSlotIndex ?? 0
        batchStartSlotIndex = nil
        for item in items {
            while slotIdx < template.slots.count && template.slots[slotIdx].assignedVideoURL != nil {
                slotIdx += 1
            }
            do {
                guard let movie = try await item.loadTransferable(type: MovieTransferable.self) else {
                    errorMessage = "Could not load selected video."
                    continue
                }
                let dur = await VideoHelpers.getDuration(of: movie.url)
                if slotIdx < template.slots.count {
                    let slotID = template.slots[slotIdx].id
                    template.slots[slotIdx].assignedVideoURL = movie.url
                    template.slots[slotIdx].assignedAssetID = item.itemIdentifier
                    template.slots[slotIdx].assignedVideoDuration = dur
                    template.slots[slotIdx].trimStart = 0
                    if let thumb = await VideoHelpers.generateThumbnail(for: movie.url, at: 0) {
                        thumbnails[slotID] = thumb
                    }
                    slotIdx += 1
                } else {
                    let newSlot = ClipSlot(
                        index: template.slots.count + 1,
                        duration: max(0.5, min(dur, 3.0)),
                        source: "manual",
                        assignedVideoURL: movie.url,
                        assignedAssetID: item.itemIdentifier,
                        assignedVideoDuration: dur,
                        trimStart: 0
                    )
                    template.slots.append(newSlot)
                    if let thumb = await VideoHelpers.generateThumbnail(for: movie.url, at: 0) {
                        thumbnails[newSlot.id] = thumb
                    }
                    slotIdx = template.slots.count
                }
            } catch {
                errorMessage = "Failed to load clip: \(error.localizedDescription)"
            }
        }
        batchPickerItems = []
        isLoadingClips = false
        if hasAssignedClips {
            schedulePlayerRebuild()
        }
    }
    
    private func assignSingleClip(_ item: PhotosPickerItem, to slotID: UUID) async {
        guard let idx = template.slots.firstIndex(where: { $0.id == slotID }) else { return }
        isLoadingClips = true
        errorMessage = nil
        do {
            if let movie = try await item.loadTransferable(type: MovieTransferable.self) {
                let dur = await VideoHelpers.getDuration(of: movie.url)
                template.slots[idx].assignedVideoURL = movie.url
                template.slots[idx].assignedAssetID = item.itemIdentifier
                template.slots[idx].assignedVideoDuration = dur
                template.slots[idx].trimStart = 0
                if let thumb = await VideoHelpers.generateThumbnail(for: movie.url, at: 0) {
                    thumbnails[slotID] = thumb
                }
                schedulePlayerRebuild()
            } else {
                errorMessage = "Could not load selected video."
            }
        } catch {
            errorMessage = "Failed to load clip: \(error.localizedDescription)"
        }
        singlePickerItem = nil
        isLoadingClips = false
    }
    
    private func addSlot() {
        let nextIdx = template.slots.count + 1
        let newSlot = ClipSlot(index: nextIdx, duration: 1.50, source: "manual")
        template.slots.append(newSlot)
        selectedSlotID = newSlot.id
        reindexSlots()
    }
    
    private func duplicateSlot(at idx: Int) {
        var copy = template.slots[idx]
        copy.id = UUID()
        template.slots.insert(copy, at: idx + 1)
        if let thumb = thumbnails[template.slots[idx].id] {
            thumbnails[copy.id] = thumb
        }
        selectedSlotID = copy.id
        reindexSlots()
        schedulePlayerRebuild()
    }
    
    private func splitSlot(id: UUID) {
        guard let idx = template.slots.firstIndex(where: { $0.id == id }) else { return }
        let half = max(0.30, (template.slots[idx].duration / 2.0 * 100).rounded() / 100)
        template.slots[idx].duration = half
        let newSlot = ClipSlot(index: idx + 2, duration: half, source: "manual")
        template.slots.insert(newSlot, at: idx + 1)
        reindexSlots()
        schedulePlayerRebuild()
    }
    
    private func deleteSlot(id: UUID) {
        guard template.slots.count > 1 else { return }
        template.slots.removeAll { $0.id == id }
        if selectedSlotID == id {
            selectedSlotID = template.slots.first?.id
        }
        reindexSlots()
        schedulePlayerRebuild()
    }
    
    private func reindexSlots() {
        for i in template.slots.indices {
            template.slots[i].index = i + 1
        }
    }
    
    private func exportReel() async {
        isExporting = true
        errorMessage = nil
        statusBanner = nil
        do {
            let outURL = try await ReelExporter.shared.exportMP4(
                template: template,
                externalAudioURL: resolvedAudioURL,
                resolution: exportResolution,
                fps: exportFPS
            )
            try await ReelExporter.shared.saveToPhotos(videoURL: outURL)
            exportedURL = outURL
            statusBanner = "Saved \(exportResolution.rawValue) \(exportFPS)fps MP4 to Photos!"
        } catch {
            errorMessage = error.localizedDescription
        }
        isExporting = false
    }
}
