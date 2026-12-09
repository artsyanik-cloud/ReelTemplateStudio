import SwiftUI
import UniformTypeIdentifiers

struct AudioPickerSheet: View {
    let referenceURL: String?
    let localReferenceVideoURL: URL?
    @Binding var selectedMode: AudioSourceMode
    @Binding var customAudioLink: String
    @Binding var resolvedAudioURL: URL?
    @Binding var resolvedAudioLabel: String
    
    @ObservedObject private var config = ServerConfig.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showFileImporter = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Choose Audio Source") {
                    if let refURL = referenceURL, !refURL.isEmpty {
                        Button {
                            Task { await fetchAudio(from: refURL, mode: .referenceVideo, label: "Reference Video Audio") }
                        } label: {
                            Label("Use Same Reference Video Audio", systemImage: "sparkles.tv")
                        }
                    } else if let localRef = localReferenceVideoURL {
                        Button {
                            selectedMode = .referenceVideo
                            resolvedAudioURL = localRef
                            resolvedAudioLabel = "Reference Video Audio (Local)"
                            dismiss()
                        } label: {
                            Label("Use Same Reference Video Audio", systemImage: "sparkles.tv")
                        }
                    }
                    
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Pick Local Audio / Video File", systemImage: "folder")
                    }
                    
                    Button(role: .destructive) {
                        selectedMode = .none
                        resolvedAudioURL = nil
                        resolvedAudioLabel = "Original Clip Audio Only"
                        dismiss()
                    } label: {
                        Label("No Added Audio (Keep Clip Audio)", systemImage: "speaker.wave.2")
                    }
                }
                
                Section("Or Fetch from Instagram / YouTube Link") {
                    TextField("https://www.instagram.com/reel/... or youtu.be/...", text: $customAudioLink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    
                    Button {
                        Task {
                            await fetchAudio(
                                from: customAudioLink.trimmingCharacters(in: .whitespacesAndNewlines),
                                mode: .customLink,
                                label: "Audio from Link"
                            )
                        }
                    } label: {
                        HStack {
                            Text("Download & Attach Audio")
                            Spacer()
                            if isLoading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(customAudioLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                }
                
                if let err = errorMessage {
                    Section {
                        Text(err)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Reel Audio")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .movie, .mpeg4Audio, .mp3, .wav]
            ) { result in
                switch result {
                case .success(let url):
                    let granted = url.startAccessingSecurityScopedResource()
                    let dest = FileManager.default.temporaryDirectory
                        .appendingPathComponent("local_audio_\(UUID().uuidString).\(url.pathExtension)")
                    try? FileManager.default.copyItem(at: url, to: dest)
                    if granted { url.stopAccessingSecurityScopedResource() }
                    selectedMode = .localFile
                    resolvedAudioURL = dest
                    resolvedAudioLabel = url.lastPathComponent
                    dismiss()
                case .failure(let err):
                    errorMessage = err.localizedDescription
                }
            }
        }
    }
    
    private func fetchAudio(from urlString: String, mode: AudioSourceMode, label: String) async {
        isLoading = true
        errorMessage = nil
        do {
            let localM4A = try await BackendClient.shared.downloadAudio(
                baseURL: config.baseURL,
                mediaURL: urlString
            )
            selectedMode = mode
            resolvedAudioURL = localM4A
            resolvedAudioLabel = label
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
