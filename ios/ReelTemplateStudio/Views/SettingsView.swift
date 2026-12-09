import SwiftUI

struct SettingsView: View {
    @ObservedObject private var config = ServerConfig.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var testing = false
    @State private var statusMessage: String?
    @State private var isHealthy = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Python Analysis & Audio Server") {
                    TextField("https://your-server.onrender.com", text: $config.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text("Test Server Connection")
                            Spacer()
                            if testing {
                                ProgressView()
                            }
                        }
                    }
                    
                    if let msg = statusMessage {
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(isHealthy ? .green : .red)
                    }
                }
                
                Section("How It Works") {
                    Text("Paste an Instagram Reel or YouTube link to automatically detect visual scene cuts and audio beats, or analyze a local reference video on-device. Deploy the included `backend/` folder to Render/Railway for free, or run it on your Mac over Wi-Fi.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Server Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
    
    private func testConnection() async {
        testing = true
        statusMessage = nil
        do {
            let ok = try await BackendClient.shared.checkHealth(baseURL: config.baseURL)
            isHealthy = ok
            statusMessage = ok ? "Connected! Server is healthy." : "Server responded with an error."
        } catch {
            isHealthy = false
            statusMessage = "Connection failed: \(error.localizedDescription)"
        }
        testing = false
    }
}
