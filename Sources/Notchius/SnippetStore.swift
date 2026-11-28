import Foundation

struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var value: String
    /// Сокращение для «Замен текста» macOS (например «;почта»). Может быть пустым.
    var shortcut = ""

    init(title: String, value: String, shortcut: String = "") {
        self.title = title
        self.value = value
        self.shortcut = shortcut
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        value = try c.decode(String.self, forKey: .value)
        shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut) ?? ""
    }
}

/// Заготовки хранятся обычным JSON-файлом в контейнере приложения
/// (~/Library/Containers/app.darik.notch/Data/Library/Application Support/Notchius/snippets.json).
final class SnippetStore: ObservableObject {
    @Published private(set) var snippets: [Snippet] = []
    @Published private(set) var error: String?

    private let fileURL = DataFolder.url.appendingPathComponent("snippets.json")

    init() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            snippets = try JSONDecoder().decode([Snippet].self, from: data)
        } catch {
            // Файл не трогаем, чтобы не затереть его при следующем сохранении.
            self.error = "Не удалось прочитать snippets.json"
        }
    }

    /// Файл для «Системные настройки → Клавиатура → Замены текста»: его можно просто перетащить в список.
    /// Возвращает nil, если ни у одной заготовки нет сокращения.
    func exportTextReplacements() -> URL? {
        let items = snippets
            .filter { !$0.shortcut.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { ["shortcut": $0.shortcut.trimmingCharacters(in: .whitespaces), "phrase": $0.value] }
        guard !items.isEmpty,
              let data = try? PropertyListSerialization.data(fromPropertyList: items, format: .xml, options: 0) else {
            return nil
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Замены текста Notchius.plist")
        return (try? data.write(to: url, options: .atomic)) != nil ? url : nil
    }

    func upsert(_ s: Snippet) {
        if let i = snippets.firstIndex(where: { $0.id == s.id }) { snippets[i] = s } else { snippets.append(s) }
        save()
    }

    func delete(_ s: Snippet) {
        snippets.removeAll { $0.id == s.id }
        save()
    }

    private func save() {
        guard error == nil else { return }
        do {
            let data = try JSONEncoder().encode(snippets)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            self.error = "Не удалось сохранить заготовки"
        }
    }
}
