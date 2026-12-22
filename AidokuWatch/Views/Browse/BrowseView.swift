import SwiftUI

struct BrowseView: View {
    @ObservedObject private var sourceManager = SourceManager.shared

    var body: some View {
        List {
            if sourceManager.enabledSources.isEmpty {
                EmptyStateView(icon: "safari", title: "No sources installed",
                               message: "Add a source in Settings → Sources.")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }

            ForEach(sourceManager.enabledSources) { record in
                NavigationLink(destination: SourceBrowseView(record: record)) {
                    HStack(spacing: 6) {
                        Image(systemName: SourceType(rawValue: record.type)?.iconSystemName ?? "book.closed")
                            .font(.footnote)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(record.name).font(.footnote).lineLimit(1)
                            Text(subtitle(record))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            NavigationLink(destination: SourcesSettingsView()) {
                Label("Manage Sources", systemImage: "plus.circle")
                    .font(.footnote)
            }

            NavigationLink(destination: ImportView()) {
                Label("Import Files", systemImage: "square.and.arrow.down")
                    .font(.footnote)
            }
        }
        .onAppear { sourceManager.refresh() }
    }

    private func subtitle(_ record: SourceRecord) -> String {
        let type = SourceType(rawValue: record.type)?.label ?? record.type
        if let base = record.baseURL, let host = URL(string: base)?.host {
            return "\(type) · \(host)"
        }
        return type
    }
}
