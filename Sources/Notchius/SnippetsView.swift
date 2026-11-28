import SwiftUI

struct SnippetsView: View {
    @EnvironmentObject var store: SnippetStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var shelf: ShelfStore
    @State private var query = ""
    @State private var editing: Snippet?

    private var filtered: [Snippet] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return store.snippets }
        return store.snippets.filter {
            $0.title.lowercased().contains(q) || $0.value.lowercased().contains(q) || $0.shortcut.lowercased().contains(q)
        }
    }

    var body: some View {
        content
            .onChange(of: state.isOpen) { _, open in
                if !open { editing = nil }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let draft = editing {
            SnippetForm(draft: draft) { result in
                if let result { store.upsert(result) }
                editing = nil
                state.isEditing = false
            }
            .onAppear { state.isEditing = true }
            .onDisappear { state.isEditing = false }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    TextField("Поиск", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    IconButton(systemName: "keyboard", size: 11, help: "Сокращения → Замены текста macOS") {
                        exportReplacements()
                    }
                    IconButton(systemName: "plus", size: 11, help: "Новая заготовка") {
                        editing = Snippet(title: "", value: "")
                    }
                }
                .padding(.leading, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.faint))

                if let error = store.error {
                    Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                }

                if store.snippets.isEmpty {
                    EmptyHint(icon: "pin", title: "Заготовок пока нет",
                              subtitle: "Нажмите «+», чтобы добавить почту, телефон или ссылку")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filtered) { s in
                                SnippetRow(snippet: s) { editing = s }
                            }
                        }
                    }
                }
            }
        }
    }
}

extension SnippetsView {
    /// Выгружает сокращения в файл для «Замен текста» и кладёт его на полку.
    func exportReplacements() {
        guard let url = store.exportTextReplacements() else {
            state.flash("Добавьте сокращения к заготовкам")
            return
        }
        shelf.add(url)
        if let settings = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(settings)
        }
        state.flash("Файл на полке → перетащите в «Замены текста»")
    }
}

private struct SnippetRow: View {
    let snippet: Snippet
    let onEdit: () -> Void
    @EnvironmentObject var store: SnippetStore
    @EnvironmentObject var state: NotchState
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: Self.icon(for: snippet))
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
                .frame(width: 14)
            Text(snippet.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if !snippet.shortcut.isEmpty {
                Text(snippet.shortcut)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Theme.hover))
            }
            Text(snippet.value)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            if hover {
                IconButton(systemName: "pencil", size: 10, help: "Изменить", action: onEdit)
                IconButton(systemName: "trash", size: 10, help: "Удалить") { store.delete(snippet) }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            Pasteboard.copy(snippet.value)
            state.flash("Скопировано")
        }
    }

    static func icon(for s: Snippet) -> String {
        let v = s.value.trimmingCharacters(in: .whitespaces).lowercased()
        if v.hasPrefix("http") { return "link" }
        if v.hasPrefix("@") || v.contains("t.me/") { return "paperplane" }
        if v.contains("@") && v.contains(".") { return "envelope" }
        let digits = v.filter(\.isNumber).count
        if digits >= 7 && v.allSatisfy({ $0.isNumber || " +-()".contains($0) }) { return "phone" }
        return "text.quote"
    }
}

private struct SnippetForm: View {
    @State var draft: Snippet
    let onDone: (Snippet?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            field("Название", text: $draft.title)
            field("Значение", text: $draft.value)
            field("Сокращение для «Замен текста», например ;почта (необязательно)", text: $draft.shortcut)
            HStack {
                Spacer()
                Button("Отмена") { onDone(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить") { onDone(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty || draft.value.isEmpty)
            }
            .font(.system(size: 11))
        }
    }

    @ViewBuilder
    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
        .textFieldStyle(.plain)
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.faint))
    }
}
