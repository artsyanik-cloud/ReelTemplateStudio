import PhotosUI
import SwiftUI

struct TemplateAnalyzerView: View {
    @ObservedObject private var config = ServerConfig.shared
    @ObservedObject private var store = TemplateStore.shared
    
    @State private var urlInput = ""
    @State private var analysisMode: AnalysisMode = .hybrid
    @State private var selectedLocalItem: PhotosPickerItem?
    @State private var localVideoURL: URL?
    
    @State private var isAnalyzing = false
    @State private var errorMessage: String?
    @State private var analyzedTemplate: ReelTemplate?
    @State private var savedBanner = false
    @State private var openEditor = false
    
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reference Video or Link")
                        .font(.headline)
                    
                    TextField("Paste Instagram Reel or YouTube URL", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    
                    Picker("Cut Detection", selection: $analysisMode) {
                        ForEach(AnalysisMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    HStack(spacing: 12) {
                        Button {
                            Task { await analyzeLink() }
                        } label: {
                            HStack {
                                Image(systemName: "wand.and.stars")
                                Text("Analyze Link")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzing)
                        
                        PhotosPicker(selection: $selectedLocalItem, matching: .videos) {
                            HStack {
                                Image(systemName: "photo.on.rectangle")
                                Text("Pick Video")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isAnalyzing)
                    }
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                
                if isAnalyzing {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Analyzing cuts, beats, color grade, ratio & transitions...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 24)
                }
                
                if let err = errorMessage {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                if let template = analyzedTemplate {
                    vnPreviewCard(template)
                }
            }
            .padding()
        }
        .navigationTitle("Analyze Reference")
        .onChange(of: selectedLocalItem) { newItem in
            guard let newItem else { return }
            Task { await analyzeLocalPickerItem(newItem) }
        }
        .navigationDestination(isPresented: $openEditor) {
            if let template = analyzedTemplate {
                ProjectEditorView(
                    template: template,
                    localReferenceVideoURL: localVideoURL
                )
            }
        }
    }
    
    @ViewBuilder
    private func vnPreviewCard(_ template: ReelTemplate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(template.clipCount) Clips • \(String(format: "%.2f", template.totalDuration))s Total")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(template.aspectRatio.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.2))
                    .foregroundStyle(.orange)
                    .clipShape(Capsule())
            }
            
            // Detected Look & Color Pills
            HStack(spacing: 8) {
                Label(template.colorGrade.displayName, systemImage: "camera.filters")
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(.tertiarySystemBackground))
                    .clipShape(Capsule())
                
                Label("Warmth \(String(format: "%+.2f", template.colorAdjust.warmth))", systemImage: "sun.max")
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(.tertiarySystemBackground))
                    .clipShape(Capsule())
            }
            
            SlotTimelineBar(slots: template.slots)
                .frame(height: 22)
            
            VStack(spacing: 8) {
                ForEach(template.slots) { slot in
                    HStack {
                        Text("Clip \(slot.index)")
                            .font(.subheadline.bold())
                            .frame(width: 60, alignment: .leading)
                        
                        Text(String(format: "%.2fs", slot.duration))
                            .font(.subheadline.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(.tertiarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        
                        Text(slot.transition.displayName)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.2))
                            .clipShape(Capsule())
                        
                        if slot.effect != .none {
                            Text(slot.effect.displayName)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue.opacity(0.2))
                                .clipShape(Capsule())
                        }
                        
                        if slot.layout != .full {
                            Text(slot.layout.rawValue)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2))
                                .clipShape(Capsule())
                        }
                        
                        if let cg = slot.colorGradeOverride {
                            Text(cg.displayName)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.gray.opacity(0.25))
                                .clipShape(Capsule())
                        }
                        
                        Spacer()
                        
                        Text(slot.source.uppercased())
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
            
            HStack(spacing: 12) {
                Button {
                    store.saveTemplate(template)
                    savedBanner = true
                } label: {
                    Label(savedBanner ? "Saved!" : "Save Template", systemImage: savedBanner ? "checkmark.circle.fill" : "bookmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                
                Button {
                    openEditor = true
                } label: {
                    Label("Open Editor", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    private func analyzeLink() async {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isAnalyzing = true
        errorMessage = nil
        savedBanner = false
        localVideoURL = nil
        do {
            let result = try await BackendClient.shared.analyzeURL(
                baseURL: config.baseURL,
                mediaURL: trimmed,
                mode: analysisMode
            )
            analyzedTemplate = result
        } catch {
            errorMessage = error.localizedDescription
        }
        isAnalyzing = false
    }
    
    private func analyzeLocalPickerItem(_ item: PhotosPickerItem) async {
        isAnalyzing = true
        errorMessage = nil
        savedBanner = false
        do {
            guard let movie = try await item.loadTransferable(type: MovieTransferable.self) else {
                throw NSError(domain: "Picker", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not load selected video."])
            }
            localVideoURL = movie.url
            let result = try await OnDeviceAnalyzer.shared.analyzeLocalVideo(
                url: movie.url,
                title: "Local Reference (\(Date().formatted(date: .omitted, time: .shortened)))"
            )
            analyzedTemplate = result
        } catch {
            errorMessage = error.localizedDescription
        }
        isAnalyzing = false
    }
}

struct SlotTimelineBar: View {
    let slots: [ClipSlot]
    private let colors: [Color] = [.pink, .purple, .blue, .teal, .orange, .indigo, .mint]
    
    var body: some View {
        GeometryReader { geo in
            let total = max(0.1, slots.reduce(0) { $0 + $1.duration })
            HStack(spacing: 2) {
                ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                    let width = max(6, (slot.duration / total) * (geo.size.width - CGFloat(max(0, slots.count - 1)) * 2))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(colors[idx % colors.count].opacity(slot.assignedVideoURL != nil ? 1.0 : 0.45))
                        .frame(width: width)
                        .overlay(
                            Text("\(slot.index)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        )
                }
            }
        }
    }
}
