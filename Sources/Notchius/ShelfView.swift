import SwiftUI

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var screenshots: ScreenshotWatcher

    var body: some View {
        if shelf.items.isEmpty {
            VStack(spacing: 6) {
                emptyDropZone
                if screenshots.folder == nil {
                    Button("Добавлять скриншоты на полку автоматически…") { screenshots.chooseFolder() }
                        .buttonStyle(HoverButtonStyle())
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
            }
        } else {
            filledShelf
        }
    }

    private var emptyDropZone: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(state.isDropTargeted ? Color.white : Theme.secondary.opacity(0.6))
            .overlay(EmptyHint(icon: "tray.and.arrow.down", title: "Перетащите файлы сюда",
                               subtitle: "Они подождут на полке, пока вы их не вытащите"))
    }

    private var filledShelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items) { item in
                            ShelfCard(item: item)
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: shelf.items)
                }
                .onChange(of: shelf.items.first?.id) { _, first in
                    if let first { withAnimation { proxy.scrollTo(first, anchor: .leading) } }
                }
            }
            HStack(spacing: 2) {
                Text(shelf.selected.isEmpty ? "Файлов: \(shelf.items.count)" : "Выбрано: \(shelf.selected.count)")
                    .foregroundStyle(Theme.secondary)
                Spacer()
                if !shelf.allSelected {
                    Button("Выбрать все") { shelf.selectAll() }
                }
                if !shelf.selected.isEmpty {
                    Button("Снять выбор") { shelf.selected.removeAll() }
                }
                Button { FileActions.airDrop(shelf.chosenURLs) } label: {
                    Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
                }
                Button {
                    state.flash("Упаковываю…")
                    FileActions.zip(shelf.chosenURLs) { zip in
                        guard let zip else { state.flash("Не удалось упаковать"); return }
                        shelf.add(zip)
                        state.flash("Архив на полке")
                    }
                } label: {
                    Label("ZIP", systemImage: "doc.zipper")
                }
                Button("Finder") { shelf.revealSelectedOrAll() }
                if shelf.selected.isEmpty {
                    Button("Очистить полку") { shelf.clear() }
                } else {
                    Button("Удалить") { trash(shelf.selected) }
                        .buttonStyle(HoverButtonStyle(destructive: true))
                }
            }
            .font(.system(size: 11))
            .buttonStyle(HoverButtonStyle())
        }
    }

    private func trash(_ ids: Set<UUID>) {
        Self.trash(ids, shelf: shelf, state: state)
    }

    static func trash(_ ids: Set<UUID>, shelf: ShelfStore, state: NotchState) {
        let done = shelf.trash(ids)
        state.flash(done == ids.count ? "В Корзине" : "Не удалось удалить: \(ids.count - done)")
    }
}

private struct ShelfCard: View {
    let item: ShelfItem
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var state: NotchState
    @State private var hover = false

    var body: some View {
        let isSelected = shelf.selected.contains(item.id)
        VStack(spacing: 6) {
            Group {
                if let img = shelf.thumbnails[item.id] {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "doc")
                }
            }
            .frame(width: 56, height: 50)
            Text(item.url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 26, alignment: .top)
        }
        .padding(8)
        .frame(width: 92, height: 110)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(hover || isSelected ? Theme.hover : Theme.faint)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.white.opacity(0.8) : Color.white.opacity(0.15), lineWidth: 1)
        )
        .overlay(alignment: .topLeading) {
            if isSelected || hover {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .padding(5)
            }
        }
        .overlay(
            DragSource(
                urls: { shelf.dragURLs(for: item) },
                image: { url in
                    shelf.items.first { $0.url == url }.flatMap { shelf.thumbnails[$0.id] }
                        ?? NSWorkspace.shared.icon(forFile: url.path)
                },
                onClick: { shelf.toggle(item) },
                onHover: { hover = $0 },
                onDragChange: { state.internalDrag = $0 }
            )
        )
        .overlay(alignment: .topTrailing) {
            if hover {
                IconButton(systemName: "trash", size: 9, help: "Удалить (в Корзину)") {
                    ShelfView.trash([item.id], shelf: shelf, state: state)
                }
                .padding(1)
            }
        }
        .help(item.url.path)
    }
}
