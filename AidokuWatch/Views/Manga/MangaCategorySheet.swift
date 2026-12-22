import SwiftUI

/// Category assignment for one manga.
struct MangaCategorySheet: View {
    let mangaID: String
    @Environment(\.presentationMode) private var presentationMode
    @State private var categories: [Category] = []
    @State private var selected: Set<String> = []
    @State private var newName = ""

    var body: some View {
        List {
            Section(header: Text("Categories")) {
                ForEach(categories) { category in
                    Button {
                        if selected.contains(category.id) {
                            selected.remove(category.id)
                        } else {
                            selected.insert(category.id)
                        }
                        CategoryManager.shared.setCategories(selected, for: mangaID)
                        Haptics.play(.tap)
                    } label: {
                        HStack {
                            Text(category.name).font(.footnote)
                            Spacer()
                            if selected.contains(category.id) {
                                Image(systemName: "checkmark").font(.caption2)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            CategoryManager.shared.delete(id: category.id)
                            categories = CategoryManager.shared.all()
                            selected = Set(CategoryManager.shared.categories(for: mangaID).map { $0.id })
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                if categories.isEmpty {
                    Text("No categories yet").font(.caption2).foregroundColor(.secondary)
                }
            }

            Section(header: Text("New Category")) {
                TextField("Name", text: $newName)
                Button("Create") {
                    guard let category = CategoryManager.shared.create(name: newName) else { return }
                    categories = CategoryManager.shared.all()
                    selected.insert(category.id)
                    CategoryManager.shared.setCategories(selected, for: mangaID)
                    newName = ""
                }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Button("Done") {
                presentationMode.wrappedValue.dismiss()
            }
        }
        .onAppear {
            categories = CategoryManager.shared.all()
            selected = Set(CategoryManager.shared.categories(for: mangaID).map { $0.id })
        }
    }
}
