import SwiftUI

struct NotesView: View {
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var state: NotchState
    @FocusState private var editorFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 6) {
                Button {
                    notes.create()
                    editorFocused = true
                } label: {
                    Label("Новая заметка", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.faint))
                }
                .buttonStyle(.plain)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(notes.notes) { note in
                            NoteRow(note: note, selected: note.id == notes.selectedID)
                        }
                    }
                }
            }
            .frame(width: 150)

            if let note = notes.selected {
                TextEditor(text: Binding(get: { note.text }, set: { notes.update(note.id, text: $0) }))
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
                    .overlay(alignment: .topLeading) {
                        if note.text.isEmpty {
                            Text("Набросай что-нибудь…")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .allowsHitTesting(false)
                        }
                    }
                    .id(note.id)
            } else {
                EmptyHint(icon: "note.text", title: "Заметок пока нет", subtitle: "Нажмите «Новая заметка»")
            }
        }
        // Пока печатаешь, панель не сворачивается от ухода мыши (Esc или клик снаружи закроют её).
        .onChange(of: editorFocused) { _, focused in state.isTyping = focused }
        .onDisappear { state.isTyping = false }
    }
}

private struct NoteRow: View {
    let note: Note
    let selected: Bool
    @EnvironmentObject var notes: NotesStore
    @State private var hover = false

    var body: some View {
        HStack(spacing: 4) {
            Text(note.title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
            Spacer(minLength: 0)
            if hover {
                IconButton(systemName: "trash", size: 9, help: "Удалить заметку") { notes.delete(note.id) }
            }
        }
        .padding(.leading, 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.hover : hover ? Theme.faint : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { notes.selectedID = note.id }
    }
}
