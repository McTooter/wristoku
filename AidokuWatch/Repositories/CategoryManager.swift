import Foundation

/// Categories and their manga membership.
final class CategoryManager {
    static let shared = CategoryManager()
    private let db = WatchDatabase.shared

    private init() {}

    func all() -> [Category] {
        (try? db.perform { connection -> [Category] in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT id, name, sort_key FROM categories ORDER BY sort_key, name COLLATE NOCASE;")
            var categories: [Category] = []
            while try statement.step() {
                categories.append(Category(id: statement.requiredText(0),
                                           name: statement.requiredText(1),
                                           sortKey: statement.int(2)))
            }
            return categories
        }) ?? []
    }

    /// All (manga -> categories) memberships in one query.
    func memberships() -> [String: [Category]] {
        (try? db.perform { connection -> [String: [Category]] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT mc.manga_id, c.id, c.name, c.sort_key
            FROM manga_categories mc
            JOIN categories c ON c.id = mc.category_id
            ORDER BY c.sort_key, c.name;
            """)
            var map: [String: [Category]] = [:]
            while try statement.step() {
                let mangaID = statement.requiredText(0)
                let category = Category(id: statement.requiredText(1),
                                        name: statement.requiredText(2),
                                        sortKey: statement.int(3))
                map[mangaID, default: []].append(category)
            }
            return map
        }) ?? [:]
    }

    func categories(for mangaID: String) -> [Category] {
        memberships()[mangaID] ?? []
    }

    @discardableResult
    func create(name: String) -> Category? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sortKey = (all().map { $0.sortKey }.max() ?? -1) + 1
        let category = Category(id: UUID().uuidString, name: trimmed, sortKey: sortKey)
        try? db.execute("INSERT INTO categories (id, name, sort_key) VALUES (?,?,?);") {
            $0.bind(1, category.id)
            $0.bind(2, category.name)
            $0.bind(3, category.sortKey)
        }
        return category
    }

    func rename(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? db.execute("UPDATE categories SET name = ? WHERE id = ?;") {
            $0.bind(1, trimmed)
            $0.bind(2, id)
        }
    }

    func delete(id: String) {
        try? db.transaction { connection in
            for sql in ["DELETE FROM manga_categories WHERE category_id = ?;",
                        "DELETE FROM categories WHERE id = ?;"] {
                let statement = try DatabaseStatement(database: connection, sql: sql)
                statement.bind(1, id)
                try statement.step()
            }
        }
    }

    /// Inserts a category with an externally supplied id (backup import).
    func importCategory(id: String, name: String, sortKey: Int) {
        try? db.execute("INSERT OR IGNORE INTO categories (id, name, sort_key) VALUES (?,?,?);") {
            $0.bind(1, id)
            $0.bind(2, name)
            $0.bind(3, sortKey)
        }
    }

    func setCategories(_ categoryIDs: Set<String>, for mangaID: String) {
        try? db.transaction { connection in
            let delete = try DatabaseStatement(database: connection,
                sql: "DELETE FROM manga_categories WHERE manga_id = ?;")
            delete.bind(1, mangaID)
            try delete.step()
            for categoryID in categoryIDs {
                let insert = try DatabaseStatement(database: connection,
                    sql: "INSERT OR IGNORE INTO manga_categories (manga_id, category_id) VALUES (?,?);")
                insert.bind(1, mangaID)
                insert.bind(2, categoryID)
                try insert.step()
            }
        }
    }

    func ensureDefaultCategory() {
        guard all().isEmpty else { return }
        _ = create(name: "Default")
    }
}
