import Foundation

@MainActor
final class TemplateStore: ObservableObject {
    static let shared = TemplateStore()
    
    @Published private(set) var templates: [ReelTemplate] = []
    
    private let fileURL: URL
    
    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("ReelTemplateStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("templates.json")
        load()
    }
    
    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ReelTemplate].self, from: data) else {
            templates = Self.sampleTemplates
            return
        }
        templates = decoded
    }
    
    func saveTemplate(_ template: ReelTemplate) {
        // Strip runtime-only fields by re-encoding via Codable
        if let idx = templates.firstIndex(where: { $0.id == template.id }) {
            templates[idx] = template
        } else {
            templates.insert(template, at: 0)
        }
        persist()
    }
    
    func deleteTemplate(id: UUID) {
        templates.removeAll { $0.id == id }
        persist()
    }
    
    func duplicateTemplate(_ template: ReelTemplate) {
        var copy = template
        copy.id = UUID()
        copy.name = "\(template.name) Copy"
        copy.createdAt = Date()
        templates.insert(copy, at: 0)
        persist()
    }
    
    private func persist() {
        if let data = try? JSONEncoder().encode(templates) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
    
    static let sampleTemplates: [ReelTemplate] = [
        ReelTemplate(
            name: "Fast Travel Recap (6 Clips)",
            referenceURL: nil,
            slots: [
                ClipSlot(index: 1, duration: 1.40, source: "visual+beat"),
                ClipSlot(index: 2, duration: 0.85, source: "visual+beat"),
                ClipSlot(index: 3, duration: 0.85, source: "beat"),
                ClipSlot(index: 4, duration: 1.60, source: "visual+beat"),
                ClipSlot(index: 5, duration: 1.10, source: "visual"),
                ClipSlot(index: 6, duration: 2.20, source: "end")
            ]
        )
    ]
}
