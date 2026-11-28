import Foundation

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var updated: Date

    var title: String {
        text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces).nonEmpty ?? "Пустая заметка"
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Заметки — JSON-файл в контейнере приложения, сохраняются автоматически.
final class NotesStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published var selectedID: UUID?

    private var saveWork: DispatchWorkItem?
    private let fileURL = DataFolder.url.appendingPathComponent("notes.json")

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([Note].self, from: data) {
            notes = list
        }
        selectedID = notes.first?.id
    }

    var selected: Note? { notes.first { $0.id == selectedID } }

    func create() {
        // Пустую заметку не плодим — просто переходим к ней.
        if let empty = notes.first(where: { $0.text.isEmpty }) {
            selectedID = empty.id
            return
        }
        let note = Note(text: "", updated: Date())
        notes.insert(note, at: 0)
        selectedID = note.id
        scheduleSave()
    }

    func update(_ id: UUID, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }), notes[i].text != text else { return }
        notes[i].text = text
        notes[i].updated = Date()
        scheduleSave()
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if selectedID == id { selectedID = notes.first?.id }
        scheduleSave()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(notes) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
