import SwiftUI

struct SourcesSettingsView: View {
    @ObservedObject private var sourceManager = SourceManager.shared

    var body: some View {
        List {
            ForEach(sourceManager.sources) { record in
                NavigationLink(destination: SourceEditorView(existing: record)) {
                    HStack(spacing: 5) {
                        Image(systemName: SourceType(rawValue: record.type)?.iconSystemName ?? "book")
                            .font(.footnote)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(record.name).font(.footnote)
                            Text(SourceType(rawValue: record.type)?.label ?? record.type)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if record.type != SourceType.local.rawValue {
                        Button {
                            sourceManager.removeSource(key: record.key)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }

            NavigationLink(destination: SourceEditorView()) {
                Label("Add Source", systemImage: "plus")
                    .font(.footnote)
            }

            Section {
                Text("Aidoku WASM (.aix) sources cannot run on Apple Watch. Use the iPhone app for those; library and progress can still be synced here.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Sources")
        .onAppear { sourceManager.refresh() }
    }
}

struct SourceEditorView: View {
    let existing: SourceRecord?
    @ObservedObject private var sourceManager = SourceManager.shared
    @Environment(\.presentationMode) private var presentationMode

    @State private var type: SourceType
    @State private var name: String
    @State private var baseURL: String
    @State private var username: String
    @State private var password: String

    init(existing: SourceRecord? = nil) {
        self.existing = existing
        let type = existing.flatMap { SourceType(rawValue: $0.type) } ?? .komga
        _type = State(initialValue: type)
        _name = State(initialValue: existing?.name ?? type.label)
        _baseURL = State(initialValue: existing?.baseURL ?? "")
        _username = State(initialValue: existing?.username ?? "")
        _password = State(initialValue: "")
    }

    var body: some View {
        List {
            if existing == nil {
                Picker("Type", selection: $type) {
                    ForEach(SourceType.allCases, id: \.self) { sourceType in
                        Text(sourceType.label).tag(sourceType)
                    }
                }
                .onChange(of: type) { newType in
                    if name == SourceType.komga.label || name.isEmpty {
                        name = newType.label
                    }
                }
            }

            TextField("Name", text: $name)

            if type.needsServerURL {
                TextField("Server URL", text: $baseURL)
                TextField("Username / email", text: $username)
                TextField("Password / API key", text: $password)
            }

            Text(type.helpText)
                .font(.system(size: 10))
                .foregroundColor(.secondary)

            Button(existing == nil ? "Add Source" : "Save") {
                save()
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)

            if let record = existing, record.type != SourceType.local.rawValue {
                Button("Delete Source") {
                    sourceManager.removeSource(key: record.key)
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
        .navigationTitle(existing == nil ? "New Source" : "Edit Source")
    }

    private func save() {
        if let record = existing {
            var updated = record
            updated.name = name
            updated.baseURL = type.needsServerURL ? baseURL : nil
            updated.username = type.needsCredentials ? username : nil
            sourceManager.updateSource(updated, password: password)
        } else {
            _ = sourceManager.addSource(type: type, name: name,
                                        baseURL: type.needsServerURL ? baseURL : nil,
                                        username: type.needsCredentials ? username : nil,
                                        password: type.needsCredentials ? password : nil)
        }
        presentationMode.wrappedValue.dismiss()
    }
}
