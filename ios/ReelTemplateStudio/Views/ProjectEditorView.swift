import AVKit
import PhotosUI
import SwiftUI

struct ProjectEditorView: View {
    @State var template: ReelTemplate
    let localReferenceVideoURL: URL?
    
    @ObservedObject private var store = TemplateStore.shared
    @ObservedObject private var config = ServerConfig.shared
    
    @State private var batchPickerItems: [PhotosPickerItem] = []
    @State private var audioMode: AudioSourceMode = .none
    @State private var customAudioLink: String = ""
    @State private var resolvedAudioURL: URL?
    @State private var resolvedAudioLabel: String = "Tap to choose audio (Reference / IG / YT)"
    @State private var showAudioSheet = false
    
    @State private var player: AVPlayer?
    @State private var isBuildingPreview = false
    @State private var isExporting = false
    @State private var exportedURL: URL?
    @State private var statusBanner: String?
    @State private var errorMessage: String?
    @State private var templateSaved = false
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Template Header + Save
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("Template Name", text: $template.name)
                            .font(.headline)
                        Button {
                            store.saveTemplate(template)
                            templateSaved = true
                        } label: {
                            Label(templateSaved ? "Saved" : "Save", systemImage: templateSaved ? "checkmark.circle.fill" : "bookmark")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    
                    Text("\(template.clipCount) Clips • \(String(format: "%.2f", template.totalDuration))s Total • 9:16")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    SlotTimelineBar(slots: template.slots)
                        .frame(height: 22)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                
                // Live Preview Player
                VStack(spacing: 10) {
                    if let player {
                        VideoPlayer(player: player)
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color(.tertiarySystemBackground))
                            .frame(height: 180)
                            .overlay(
                                VStack(spacing: 8) {
                                    Image(systemName: "play.rectangle.on.rectangle")
                                        .font(.largeTitle)
                                        .foregroundStyle(.secondary)
                                    Text("Assign clips below, then tap Preview")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            )
                    }
                    
                    HStack(spacing: 12) {
                        Button {
                            Task { await buildPreview() }
                        } label: {
                            HStack {
                                if isBuildingPreview { ProgressView() }
                                Label("Build Preview", systemImage: "play.fill")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBuildingPreview || !hasAssignedClips)
                        
                        Button {
                            Task { await exportReel() }
                        } label: {
                            HStack {
                                if isExporting { ProgressView() }
                                Label("Export 9:16 MP4", systemImage: "square.and.arrow.up")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isExporting || !hasAssignedClips)
                    }
                    
                    if let exportedURL {
                        ShareLink(item: exportedURL) {
                            Label("Share Exported MP4", systemImage: "paperplane")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                
                // Audio Source Prompt Card
                Button {
                    showAudioSheet = true
                } label: {
                    HStack {
                        Image(systemName: "music.note")
                            .font(.title3)
                            .foregroundStyle(.pink)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reel Audio")
                                .font(.subheadline.bold())
                            Text(resolvedAudioLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                
                // Quick Batch Fill
                PhotosPicker(
                    selection: $batchPickerItems,
                    maxSelectionCount: max(1, template.slots.count),
                    matching: .videos
                ) {
                    Label("Quick-Fill Clips from Photos", systemImage: "photo.stack")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                
                if let statusBanner {
                    Text(statusBanner)
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.green.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.red.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                
                // VN-Style Slot List
                VStack(spacing: 12) {
                    ForEach($template.slots) { $slot in
                        SlotEditorRow(
                            slot: $slot,
                            onSplit: { splitSlot(id: slot.id) },
                            onDelete: { deleteSlot(id: slot.id) }
                        )
                    }
                    
                    Button {
                        addSlot()
                    } label: {
                        Label("Add Clip Slot", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .navigationTitle("Reel Editor")
        .navigationBarTitleDisplayMode(.inline)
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
            // Prompt user for audio source on first open if reference exists and audio not chosen yet
            if resolvedAudioURL == nil && (template.referenceURL != nil || localReferenceVideoURL != nil) {
                showAudioSheet = true
            }
        }
        .onChange(of: batchPickerItems) { items in
            guard !items.isEmpty else { return }
            Task { await fillSlots(with: items) }
        }
    }
    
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
                template.slots[slotIdx].assignedVideoURL = movie.url
                template.slots[slotIdx].assignedVideoDuration = dur
                template.slots[slotIdx].trimStart = 0
                slotIdx += 1
            }
        }
        batchPickerItems = []
    }
    
    private func addSlot() {
        let nextIdx = template.slots.count + 1
        template.slots.append(ClipSlot(index: nextIdx, duration: 1.50, source: "manual"))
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
                slots: template.slots,
                externalAudioURL: resolvedAudioURL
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
                slots: template.slots,
                externalAudioURL: resolvedAudioURL
            )
            try await ReelExporter.shared.saveToPhotos(videoURL: outURL)
            exportedURL = outURL
            statusBanner = "Exported 9:16 MP4 and saved to your Photos library!"
        } catch {
            errorMessage = error.localizedDescription
        }
        isExporting = false
    }
}

struct SlotEditorRow: View {
    @Binding var slot: ClipSlot
    let onSplit: () -> Void
    let onDelete: () -> Void
    
    @State private var pickerItem: PhotosPickerItem?
    @State private var thumbnail: UIImage?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                PhotosPicker(selection: $pickerItem, matching: .videos) {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(.tertiarySystemBackground))
                            .frame(width: 56, height: 84)
                            .overlay(
                                Image(systemName: "plus")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            )
                    }
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Clip \(slot.index)")
                            .font(.headline)
                        Text(String(format: "%.2fs", slot.duration))
                            .font(.subheadline.monospacedDigit().bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Spacer()
                        Menu {
                            Button("Split Slot", action: onSplit)
                            Button("Delete Slot", role: .destructive, action: onDelete)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    Stepper(
                        "Length: \(String(format: "%.2fs", slot.duration))",
                        value: $slot.duration,
                        in: 0.30...30.0,
                        step: 0.10
                    )
                    .font(.caption)
                    
                    if let totalClipDur = slot.assignedVideoDuration {
                        let maxStart = max(0.0, totalClipDur - slot.duration)
                        if maxStart > 0.05 {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Trim Start: \(String(format: "%.2fs", slot.trimStart)) / \(String(format: "%.2fs", totalClipDur))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Slider(value: $slot.trimStart, in: 0...maxStart)
                            }
                        }
                        Toggle("Mute Clip Audio", isOn: $slot.muteOriginalAudio)
                            .font(.caption)
                    } else {
                        Text("Tap + thumbnail to pick footage from Photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onChange(of: pickerItem) { newItem in
            guard let newItem else { return }
            Task {
                if let movie = try? await newItem.loadTransferable(type: MovieTransferable.self) {
                    let dur = await VideoHelpers.getDuration(of: movie.url)
                    slot.assignedVideoURL = movie.url
                    slot.assignedVideoDuration = dur
                    slot.trimStart = 0
                    thumbnail = await VideoHelpers.generateThumbnail(for: movie.url, at: 0)
                }
            }
        }
        .task(id: slot.assignedVideoURL) {
            if let url = slot.assignedVideoURL {
                thumbnail = await VideoHelpers.generateThumbnail(for: url, at: slot.trimStart)
            } else {
                thumbnail = nil
            }
        }
    }
}
