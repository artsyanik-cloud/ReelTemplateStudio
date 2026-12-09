import SwiftUI

struct HomeView: View {
    @ObservedObject private var store = TemplateStore.shared
    @State private var showSettings = false
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        TemplateAnalyzerView()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "wand.and.stars")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(
                                    LinearGradient(
                                        colors: [.pink, .purple],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            
                            VStack(alignment: .leading, spacing: 3) {
                                Text("New from Reference Video / Link")
                                    .font(.headline)
                                Text("Paste Instagram/YouTube link or pick a video to detect clip lengths")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                
                Section("Saved Templates (\(store.templates.count))") {
                    if store.templates.isEmpty {
                        Text("No saved templates yet. Analyze a reference video to save your first VN-style template.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(store.templates) { template in
                            NavigationLink {
                                ProjectEditorView(template: template, localReferenceVideoURL: nil)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(template.name)
                                            .font(.headline)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(template.clipCount) clips • \(String(format: "%.1f", template.totalDuration))s")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    
                                    SlotTimelineBar(slots: template.slots)
                                        .frame(height: 14)
                                    
                                    Text(template.slots.map { String(format: "%.1fs", $0.duration) }.joined(separator: " • "))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deleteTemplate(id: template.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    store.duplicateTemplate(template)
                                } label: {
                                    Label("Duplicate", systemImage: "doc.on.doc")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Reel Studio")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}
