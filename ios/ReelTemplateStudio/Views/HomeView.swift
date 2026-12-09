import SwiftUI

struct HomeView: View {
    @ObservedObject private var store = TemplateStore.shared
    @State private var showSettings = false
    
    var body: some View {
        NavigationStack {
            List {
                // Branded ShaadiGatha Header Card
                Section {
                    HStack(spacing: 14) {
                        Image("BrandLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ShaadiGatha Reel Studio")
                                .font(.headline)
                                .foregroundStyle(Color(red: 0.96, green: 0.82, blue: 0.50))
                            Text("VN-style templates, color grading, transitions, FX & motion graphics")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    
                    NavigationLink {
                        TemplateAnalyzerView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "wand.and.stars")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(
                                    LinearGradient(
                                        colors: [Color(red: 0.65, green: 0.12, blue: 0.25), Color(red: 0.85, green: 0.62, blue: 0.25)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Analyze Reference Video / Link")
                                    .font(.subheadline.bold())
                                Text("Detects cuts, beats, aspect ratio, color grade & transitions")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                Section("Saved Templates (\(store.templates.count))") {
                    if store.templates.isEmpty {
                        Text("No saved templates yet. Analyze a reference video to save your first template.")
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
                                        Text(template.aspectRatio.rawValue)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.2))
                                            .foregroundStyle(.orange)
                                            .clipShape(Capsule())
                                        Text("\(template.clipCount) clips • \(String(format: "%.1f", template.totalDuration))s")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    
                                    SlotTimelineBar(slots: template.slots)
                                        .frame(height: 14)
                                    
                                    HStack(spacing: 8) {
                                        Text(template.colorGrade.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text("•")
                                            .foregroundStyle(.secondary)
                                        Text(template.slots.map { String(format: "%.1fs", $0.duration) }.joined(separator: " | "))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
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
            .navigationTitle("ShaadiGatha")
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
