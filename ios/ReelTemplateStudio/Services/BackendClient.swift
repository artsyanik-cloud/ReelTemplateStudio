import Foundation

@MainActor
final class ServerConfig: ObservableObject {
    static let shared = ServerConfig()
    
    @Published var baseURL: String {
        didSet {
            UserDefaults.standard.set(baseURL, forKey: "backend_base_url")
        }
    }
    
    private init() {
        self.baseURL = UserDefaults.standard.string(forKey: "backend_base_url") ?? "https://reel-template-studio-api.onrender.com"
    }
    
    var normalizedURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

enum BackendError: LocalizedError {
    case invalidURL
    case serverError(String)
    case networkError(Error)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server or media URL."
        case .serverError(let msg):
            return msg
        case .networkError(let err):
            return err.localizedDescription
        }
    }
}

final class BackendClient {
    static let shared = BackendClient()
    private init() {}
    
    func checkHealth(baseURL: String) async throws -> Bool {
        let clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(clean)/health") else { throw BackendError.invalidURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return false
        }
        return true
    }
    
    func analyzeURL(baseURL: String, mediaURL: String, mode: AnalysisMode) async throws -> ReelTemplate {
        let clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(clean)/analyze") else { throw BackendError.invalidURL }
        
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 120
        
        let body: [String: Any] = [
            "url": mediaURL,
            "mode": mode.apiValue,
            "scene_threshold": 0.30
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw BackendError.serverError("No HTTP response from server.")
        }
        if !(200...299).contains(http.statusCode) {
            if let errJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errJson["detail"] as? String {
                throw BackendError.serverError(detail)
            }
            throw BackendError.serverError("Server returned status \(http.statusCode).")
        }
        
        let decoded = try JSONDecoder().decode(AnalysisResponse.self, from: data)
        let slots = decoded.slots.map {
            ClipSlot(index: $0.index, duration: max(0.25, $0.duration), source: $0.source)
        }
        return ReelTemplate(
            name: decoded.title.isEmpty ? "Instagram Reel Template" : decoded.title,
            referenceURL: mediaURL,
            slots: slots
        )
    }
    
    func downloadAudio(baseURL: String, mediaURL: String) async throws -> URL {
        let clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: "\(clean)/audio") else {
            throw BackendError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "url", value: mediaURL)]
        guard let url = components.url else { throw BackendError.invalidURL }
        
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        
        let (tempURL, resp) = try await URLSession.shared.download(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BackendError.serverError("Failed to download audio from server.")
        }
        
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio_\(UUID().uuidString).m4a")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }
}
