import SwiftUI

struct HomeView: View {
    @ObservedObject private var store = TemplateStore.shared
    @State private var showSettings = false
    @State private var newBlankProject: ReelTemplate?
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image("BrandLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        
                        VStack(alignment: .leading, spacing: 3) {
                            Text("SG reelMaker")
                                .font(.title3.bold())
                                .foregroundStyle(Color(red: 0.96, green: 0.82, blue: 0.50))
                            Text("VN-style reel studio • Templates, Color, FX & Motion")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    
                    HStack(spacing: 10) {
                        Button {
                            newBlankProject = ReelTemplate(
                                name: "New Reel",
                                slots: [
                                    ClipSlot(index: 1, duration: 2.0, source: "manual"),
                                    ClipSlot(index: 2, duration: 2.0, source: "manual"),
                                    ClipSlot(index: 3, duration: 2.0, source: "manual")
                                ]
                            )
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                Text("New Project")
                                    .font(.caption.bold())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(red: 0.0, green: 0.76, blue: 1.0).opacity(0.18))
                            .foregroundStyle(Color(red: 0.0, green: 0.76, blue: 1.0))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        
                        NavigationLink {
                            TemplateAnalyzerView()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "wand.and.stars")
                                    .font(.title2)
                                Text("From IG / YT Link")
                                    .font(.caption.bold())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(red: 0.85, green: 0.62, blue: 0.25).opacity(0.20))
                            .foregroundStyle(Color(red: 0.96, green: 0.82, blue: 0.50))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                
                Section("Saved Templates (\(store.templates.count))") {
                    if store.templates.isEmpty {
                        Text("No saved templates yet. Analyze a reference video or save a project as a template.")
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
                                    
                                    HStack(spacing: 6) {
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
            .navigationTitle("SG reelMaker")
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
            .navigationDestination(item: $newBlankProject) { proj in
                ProjectEditorView(template: proj, localReferenceVideoURL: nil)
            }
        }
    }
}
