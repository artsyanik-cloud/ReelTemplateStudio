import AVKit
import PhotosUI
import SwiftUI

enum VNToolTab: String, CaseIterable, Identifiable {
    case clips = "Clips"
    case filter = "Filter"
    case adjust = "Adjust"
    case fx = "FX"
    case transition = "Transition"
    case text = "Text"
    case speed = "Speed"
    case audio = "Audio"
    case ratio = "Ratio"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .clips: return "film.stack"
        case .filter: return "camera.filters"
        case .adjust: return "slider.horizontal.3"
        case .fx: return "sparkles"
        case .transition: return "arrow.left.arrow.right.square"
        case .text: return "textformat"
        case .speed: return "speedometer"
        case .audio: return "music.note"
        case .ratio: return "aspectratio"
        }
    }
}

struct ProjectEditorView: View {
    @State var template: ReelTemplate
    let localReferenceVideoURL: URL?
    
    @ObservedObject private var store = TemplateStore.shared
    
    @State private var activeTool: VNToolTab = .clips
    @State private var selectedSlotID: UUID?
    @State private var batchPickerItems: [PhotosPickerItem] = []
    @State private var singlePickerItem: PhotosPickerItem?
    @State private var thumbnails: [UUID: UIImage] = [:]
    
    @State private var audioMode: AudioSourceMode = .none
    @State private var customAudioLink: String = ""
    @State private var resolvedAudioURL: URL?
    @State private var resolvedAudioLabel: String = "Tap to add Reference / IG / YT Audio"
    @State private var showAudioSheet = false
    
    @State private var player: AVPlayer?
    @State private var isBuildingPreview = false
    @State private var isExporting = false
    @State private var exportedURL: URL?
    @State private var statusBanner: String?
    @State private var errorMessage: String?
    @State private var templateSaved = false
    
    var body: some View {
        VStack(spacing: 0) {
            // 1. VN Preview Monitor
            previewCanvas
                .padding(.horizontal, 12)
                .padding(.top, 6)
            
            // Status / Error Banner
            if let statusBanner {
                Text(statusBanner)
                    .font(.caption)
                    .foregroundStyle(.green)
                    .padding(.vertical, 4)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.vertical, 4)
            }
            
            // 2. VN Multi-Track Timeline
            vnMultiTrackTimeline
                .padding(.vertical, 6)
                .background(Color(red: 0.08, green: 0.08, blue: 0.10))
            
            // 3. Active Tool Drawer
            ScrollView {
                activeToolPanel
                    .padding(12)
            }
            .frame(maxHeight: 230)
            .background(Color(red: 0.11, green: 0.11, blue: 0.13))
            
            // 4. VN Bottom Tool Dock
            vnBottomDock
        }
        .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    TextField("Template", text: $template.name)
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 160)
                    Text(template.aspectRatio.rawValue)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25))
                        .foregroundStyle(.orange)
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
                    Task { await exportReel() }
                } label: {
                    if isExporting {
                        ProgressView()
                    } else {
                        Text("Export")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.85, green: 0.62, blue: 0.25))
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
        .onAppear {
            if selectedSlotID == nil {
                selectedSlotID = template.slots.first?.id
            }
            if resolvedAudioURL == nil && (template.referenceURL != nil || localReferenceVideoURL != nil) {
                showAudioSheet = true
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
    }
    
    // MARK: - Preview Canvas
    private var previewCanvas: some View {
        VStack(spacing: 6) {
            ZStack {
                Color.black
                if let player {
                    VideoPlayer(player: player)
                } else {
                    VStack(spacing: 6) {
                        Image("BrandLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                            .opacity(0.85)
                        Text("Assign clips & tap Preview")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                // Live Motion Graphics overlay preview
                if let firstText = template.textOverlays.first {
                    VStack {
                        if firstText.position == .top { textOverlayPreview(firstText); Spacer() }
                        else if firstText.position == .center { Spacer(); textOverlayPreview(firstText); Spacer() }
                        else { Spacer(); textOverlayPreview(firstText) }
                    }
                    .padding(12)
                }
            }
            .aspectRatio(template.aspectRatio.aspectRatioValue, contentMode: .fit)
            .frame(maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            
            HStack(spacing: 14) {
                Button {
                    Task { await buildPreview() }
                } label: {
                    HStack(spacing: 4) {
                        if isBuildingPreview { ProgressView().controlSize(.mini) }
                        Image(systemName: "play.fill")
                        Text("Render Preview")
                    }
                    .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isBuildingPreview || !hasAssignedClips)
                
                Text("\(template.clipCount) clips • \(String(format: "%.2f", template.totalDuration))s • \(template.colorGrade.displayName)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                
                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption.bold())
                    }
                }
            }
        }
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
    
    // MARK: - VN Multi-Track Timeline
    private var vnMultiTrackTimeline: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                // Track 1: Motion Graphics / Text
                HStack(spacing: 6) {
                    Label("T", systemImage: "textformat")
                        .font(.caption2.bold())
                        .frame(width: 24)
                        .foregroundStyle(.orange)
                    
                    if template.textOverlays.isEmpty {
                        Button {
                            activeTool = .text
                        } label: {
                            Text("+ Tap to add Motion Graphics / Title")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    } else {
                        ForEach(template.textOverlays) { overlay in
                            Button {
                                activeTool = .text
                            } label: {
                                Text("\(overlay.title) (\(String(format: "%.1fs", overlay.duration)))")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.orange.opacity(0.3))
                                    .foregroundStyle(.orange)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                        }
                    }
                }
                
                // Track 2: Audio
                HStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.caption2.bold())
                        .frame(width: 24)
                        .foregroundStyle(.cyan)
                    
                    Button {
                        showAudioSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                            Text(resolvedAudioLabel)
                                .lineLimit(1)
                        }
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.22))
                        .foregroundStyle(.cyan)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
                
                // Track 3: Video Clips + Transitions
                HStack(spacing: 4) {
                    Image(systemName: "film")
                        .font(.caption2.bold())
                        .frame(width: 24)
                        .foregroundStyle(.pink)
                    
                    ForEach(Array(template.slots.enumerated()), id: \.element.id) { idx, slot in
                        let isSelected = slot.id == selectedSlotID
                        Button {
                            selectedSlotID = slot.id
                        } label: {
                            VStack(spacing: 2) {
                                ZStack(alignment: .bottomLeading) {
                                    if let img = thumbnails[slot.id] {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: max(54, CGFloat(slot.duration) * 34), height: 48)
                                            .clipped()
                                    } else {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.10))
                                            .frame(width: max(54, CGFloat(slot.duration) * 34), height: 48)
                                            .overlay(
                                                Image(systemName: "plus")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            )
                                    }
                                    
                                    Text("#\(slot.index) \(String(format: "%.1fs", slot.duration))")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.black.opacity(0.7))
                                        .foregroundStyle(.white)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(isSelected ? Color(red: 0.96, green: 0.82, blue: 0.50) : Color.clear, lineWidth: 2)
                                )
                            }
                        }
                        
                        // Transition button between clips
                        if idx < template.slots.count - 1 {
                            Button {
                                selectedSlotID = template.slots[idx + 1].id
                                activeTool = .transition
                            } label: {
                                Image(systemName: template.slots[idx + 1].transition.iconName)
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(width: 22, height: 22)
                                    .background(Color.purple.opacity(0.35))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                        }
                    }
                    
                    Button {
                        addSlot()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 12)
        }
    }
    
    // MARK: - Active Tool Panel
    @ViewBuilder
    private var activeToolPanel: some View {
        switch activeTool {
        case .clips:
            clipsToolPanel
        case .filter:
            filterToolPanel
        case .adjust:
            adjustToolPanel
        case .fx:
            fxToolPanel
        case .transition:
            transitionToolPanel
        case .text:
            textToolPanel
        case .speed:
            speedToolPanel
        case .audio:
            VStack(spacing: 10) {
                Text("Current Audio: \(resolvedAudioLabel)")
                    .font(.subheadline)
                Button("Choose Reference / Instagram / YouTube Audio") {
                    showAudioSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
        case .ratio:
            ratioToolPanel
        }
    }
    
    private var selectedSlotIndex: Int? {
        guard let id = selectedSlotID else { return template.slots.indices.first }
        return template.slots.firstIndex(where: { $0.id == id })
    }
    
    @ViewBuilder
    private var clipsToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhotosPicker(
                selection: $batchPickerItems,
                maxSelectionCount: max(1, template.slots.count),
                matching: .videos
            ) {
                Label("Quick-Fill All Slots from Photos", systemImage: "photo.stack")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            
            if let idx = selectedSlotIndex {
                let slot = template.slots[idx]
                HStack {
                    Text("Selected: Clip \(slot.index)")
                        .font(.subheadline.bold())
                    Spacer()
                    PhotosPicker(selection: $singlePickerItem, matching: .videos) {
                        Label(slot.assignedVideoURL == nil ? "Pick Clip" : "Replace", systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    
                    Button("Split") { splitSlot(id: slot.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    
                    Button(role: .destructive) { deleteSlot(id: slot.id) } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                
                Stepper(
                    "Slot Duration: \(String(format: "%.2fs", slot.duration))",
                    value: $template.slots[idx].duration,
                    in: 0.30...30.0,
                    step: 0.10
                )
                .font(.caption)
                
                if let totalDur = slot.assignedVideoDuration {
                    let maxStart = max(0.0, totalDur - slot.duration)
                    if maxStart > 0.05 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Trim Start: \(String(format: "%.2fs", slot.trimStart)) / \(String(format: "%.2fs", totalDur))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Slider(value: $template.slots[idx].trimStart, in: 0...maxStart)
                        }
                    }
                    Toggle("Mute Original Clip Audio", isOn: $template.slots[idx].muteOriginalAudio)
                        .font(.caption)
                }
            }
        }
    }
    
    @ViewBuilder
    private var filterToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Color Grade Presets")
                .font(.subheadline.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ColorGradePreset.allCases) { preset in
                        Button {
                            template.colorGrade = preset
                        } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(template.colorGrade == preset ? Color(red: 0.85, green: 0.62, blue: 0.25) : Color.white.opacity(0.12))
                                    .frame(width: 68, height: 48)
                                    .overlay(
                                        Image(systemName: "camera.filters")
                                            .foregroundStyle(template.colorGrade == preset ? .black : .white)
                                    )
                                Text(preset.displayName)
                                    .font(.caption2)
                                    .foregroundStyle(template.colorGrade == preset ? .orange : .secondary)
                            }
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private var adjustToolPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Color Adjust")
                    .font(.subheadline.bold())
                Spacer()
                Button("Reset") {
                    template.colorAdjust = .default
                }
                .font(.caption)
            }
            adjustSlider("Exposure", value: $template.colorAdjust.exposure, range: -0.5...0.5)
            adjustSlider("Contrast", value: $template.colorAdjust.contrast, range: 0.7...1.5)
            adjustSlider("Saturation", value: $template.colorAdjust.saturation, range: 0.0...1.6)
            adjustSlider("Warmth", value: $template.colorAdjust.warmth, range: -0.4...0.4)
            adjustSlider("Vignette", value: $template.colorAdjust.vignette, range: 0.0...1.0)
        }
    }
    
    private func adjustSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .frame(width: 72, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption2.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }
    
    @ViewBuilder
    private var fxToolPanel: some View {
        if let idx = selectedSlotIndex {
            VStack(alignment: .leading, spacing: 10) {
                Text("Motion & Effects for Clip \(template.slots[idx].index)")
                    .font(.subheadline.bold())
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
                                    .background(template.slots[idx].effect == fx ? Color.blue : Color.white.opacity(0.1))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private var transitionToolPanel: some View {
        if let idx = selectedSlotIndex {
            VStack(alignment: .leading, spacing: 10) {
                Text("Transition into Clip \(template.slots[idx].index)")
                    .font(.subheadline.bold())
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
        }
    }
    
    @ViewBuilder
    private var textToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Motion Graphics & Titles")
                    .font(.subheadline.bold())
                Spacer()
                Button {
                    template.textOverlays.append(
                        TextOverlayItem(title: "ShaadiGatha", subtitle: "Forever Begins")
                    )
                } label: {
                    Label("Add Title", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            
            ForEach($template.textOverlays) { $overlay in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField("Title", text: $overlay.title)
                            .textFieldStyle(.roundedBorder)
                        TextField("Subtitle", text: $overlay.subtitle)
                            .textFieldStyle(.roundedBorder)
                        Button(role: .destructive) {
                            template.textOverlays.removeAll { $0.id == overlay.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                    HStack {
                        Picker("Style", selection: $overlay.style) {
                            ForEach(TextStylePreset.allCases) { s in Text(s.rawValue).tag(s) }
                        }
                        Picker("Position", selection: $overlay.position) {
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
                    HStack {
                        Text("Start \(String(format: "%.1fs", overlay.startTime))")
                            .font(.caption2)
                        Slider(value: $overlay.startTime, in: 0...max(1, template.totalDuration))
                        Text("Dur \(String(format: "%.1fs", overlay.duration))")
                            .font(.caption2)
                        Slider(value: $overlay.duration, in: 0.5...10.0)
                    }
                }
                .padding(8)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }
    
    @ViewBuilder
    private var speedToolPanel: some View {
        if let idx = selectedSlotIndex {
            VStack(alignment: .leading, spacing: 10) {
                Text("Speed for Clip \(template.slots[idx].index): \(String(format: "%.2fx", template.slots[idx].speed))")
                    .font(.subheadline.bold())
                HStack(spacing: 10) {
                    ForEach([0.5, 0.75, 1.0, 1.5, 2.0], id: \.self) { spd in
                        Button {
                            template.slots[idx].speed = spd
                        } label: {
                            Text("\(String(format: "%g", spd))x")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(abs(template.slots[idx].speed - spd) < 0.01 ? Color.orange : Color.white.opacity(0.1))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private var ratioToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Aspect Ratio")
                .font(.subheadline.bold())
            HStack(spacing: 10) {
                ForEach(AspectRatioOption.allCases) { r in
                    Button {
                        template.aspectRatio = r
                    } label: {
                        Text(r.label)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(template.aspectRatio == r ? Color(red: 0.85, green: 0.62, blue: 0.25) : Color.white.opacity(0.1))
                            .foregroundStyle(template.aspectRatio == r ? .black : .white)
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }
    
    // MARK: - VN Bottom Dock
    private var vnBottomDock: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(VNToolTab.allCases) { tab in
                    Button {
                        if tab == .audio {
                            showAudioSheet = true
                        }
                        activeTool = tab
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 16, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(activeTool == tab ? Color(red: 0.96, green: 0.82, blue: 0.50) : .white.opacity(0.7))
                        .frame(minWidth: 44)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.09))
    }
    
    // MARK: - Helpers
    private var hasAssignedClips: Bool {
        template.slots.contains { $0.assignedVideoURL != nil }
    }
    
    private func fillSlots(with items: [PhotosPickerItem]) async {
        var slotIdx = 0
        for item in items {
            while slotIdx < template.slots.count && template.slots[slotIdx].assignedVideoURL != nil {
                slotIdx += 1
            }
            if slotIdx >= template.slots.count { break }
            if let movie = try? await item.loadTransferable(type: MovieTransferable.self) {
                let dur = await VideoHelpers.getDuration(of: movie.url)
                let slotID = template.slots[slotIdx].id
                template.slots[slotIdx].assignedVideoURL = movie.url
                template.slots[slotIdx].assignedVideoDuration = dur
                template.slots[slotIdx].trimStart = 0
                if let thumb = await VideoHelpers.generateThumbnail(for: movie.url, at: 0) {
                    thumbnails[slotID] = thumb
                }
                slotIdx += 1
            }
        }
        batchPickerItems = []
    }
    
    private func assignSingleClip(_ item: PhotosPickerItem, to slotID: UUID) async {
        guard let idx = template.slots.firstIndex(where: { $0.id == slotID }) else { return }
        if let movie = try? await item.loadTransferable(type: MovieTransferable.self) {
            let dur = await VideoHelpers.getDuration(of: movie.url)
            template.slots[idx].assignedVideoURL = movie.url
            template.slots[idx].assignedVideoDuration = dur
            template.slots[idx].trimStart = 0
            if let thumb = await VideoHelpers.generateThumbnail(for: movie.url, at: 0) {
                thumbnails[slotID] = thumb
            }
        }
        singlePickerItem = nil
    }
    
    private func addSlot() {
        let nextIdx = template.slots.count + 1
        let newSlot = ClipSlot(index: nextIdx, duration: 1.50, source: "manual")
        template.slots.append(newSlot)
        selectedSlotID = newSlot.id
        reindexSlots()
    }
    
    private func splitSlot(id: UUID) {
        guard let idx = template.slots.firstIndex(where: { $0.id == id }) else { return }
        let half = max(0.30, (template.slots[idx].duration / 2.0 * 100).rounded() / 100)
        template.slots[idx].duration = half
        let newSlot = ClipSlot(index: idx + 2, duration: half, source: "manual")
        template.slots.insert(newSlot, at: idx + 1)
        reindexSlots()
    }
    
    private func deleteSlot(id: UUID) {
        guard template.slots.count > 1 else { return }
        template.slots.removeAll { $0.id == id }
        if selectedSlotID == id {
            selectedSlotID = template.slots.first?.id
        }
        reindexSlots()
    }
    
    private func reindexSlots() {
        for i in template.slots.indices {
            template.slots[i].index = i + 1
        }
    }
    
    private func buildPreview() async {
        isBuildingPreview = true
        errorMessage = nil
        do {
            let (comp, videoComp) = try await ReelExporter.shared.buildComposition(
                template: template,
                externalAudioURL: resolvedAudioURL,
                forExport: false
            )
            let item = AVPlayerItem(asset: comp)
            item.videoComposition = videoComp
            player = AVPlayer(playerItem: item)
            player?.play()
        } catch {
            errorMessage = error.localizedDescription
        }
        isBuildingPreview = false
    }
    
    private func exportReel() async {
        isExporting = true
        errorMessage = nil
        statusBanner = nil
        do {
            let outURL = try await ReelExporter.shared.exportMP4(
                template: template,
                externalAudioURL: resolvedAudioURL
            )
            try await ReelExporter.shared.saveToPhotos(videoURL: outURL)
            exportedURL = outURL
            statusBanner = "Exported \(template.aspectRatio.rawValue) MP4 and saved to Photos!"
        } catch {
            errorMessage = error.localizedDescription
        }
        isExporting = false
    }
}
