import SwiftUI

enum DropAction: CaseIterable {
    case shelf, airDrop, zip, trash

    var title: String {
        switch self {
        case .shelf: "Полка"
        case .airDrop: "AirDrop"
        case .zip: "ZIP"
        case .trash: "Корзина"
        }
    }

    var subtitle: String {
        switch self {
        case .shelf: "Прикрепить"
        case .airDrop: "Отправить рядом"
        case .zip: "Архив на полку"
        case .trash: "Удалить"
        }
    }

    var icon: String {
        switch self {
        case .shelf: "tray.and.arrow.down"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .zip: "doc.zipper"
        case .trash: "trash"
        }
    }

    func perform(_ urls: [URL], state: NotchState, shelf: ShelfStore) {
        guard !urls.isEmpty else { return }
        switch self {
        case .shelf:
            urls.forEach(shelf.add)
            if state.isVisible(.shelf) { state.tab = .shelf }
            state.flash("На полке")
        case .airDrop:
            if !FileActions.airDrop(urls) { state.flash("AirDrop недоступен") }
        case .zip:
            state.flash("Упаковываю…")
            FileActions.zip(urls) { zip in
                guard let zip else { state.flash("Не удалось упаковать"); return }
                shelf.add(zip)
                if state.isVisible(.shelf) { state.tab = .shelf }
                state.flash("Архив на полке")
            }
        case .trash:
            let done = FileActions.trash(urls)
            state.flash(done == urls.count ? "В Корзине" : "Не удалось удалить: \(urls.count - done)")
        }
    }
}

/// Появляется, когда к панели тащат файлы: «брось на действие».
/// Сам бросок принимает корневой вид (RootDropDelegate): он знает рамки карточек и подсвечивает нужную.
struct DropActionsView: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach(DropAction.allCases, id: \.self) { DropCard(action: $0) }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct DropCard: View {
    let action: DropAction
    @EnvironmentObject var state: NotchState

    var body: some View {
        let targeted = state.hoveredDropAction == action
        let destructive = action == .trash
        VStack(spacing: 8) {
            Image(systemName: action.icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(destructive && targeted ? .red : .white)
            VStack(spacing: 2) {
                Text(action.title).font(.system(size: 12, weight: .semibold))
                Text(action.subtitle).font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(targeted ? (destructive ? Color.red.opacity(0.25) : Color.white.opacity(0.22)) : Theme.faint)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(targeted ? 0.8 : 0.12), lineWidth: targeted ? 1.5 : 1)
        )
        .scaleEffect(targeted ? 1.05 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: targeted)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { state.dropFrames[action] = geo.frame(in: .named(NotchRootView.space)) }
                    .onChange(of: geo.frame(in: .named(NotchRootView.space))) { _, f in state.dropFrames[action] = f }
            }
        )
    }
}

/// Принимает файлы на всей панели: над карточкой — её действие, иначе — на полку.
struct RootDropDelegate: DropDelegate {
    let state: NotchState
    let shelf: ShelfStore

    /// Окно выше панели (под самую высокую вкладку) — файлы принимаем только над видимой панелью.
    private func overPanel(_ info: DropInfo) -> Bool {
        info.location.y <= (state.isOpen ? state.openSize.height : state.notchSize.height) + 8
    }

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) && overPanel(info) }

    func dropEntered(info: DropInfo) {
        guard overPanel(info) else { return }
        state.isDropTargeted = true
        if !state.internalDrag { state.fileDragActive = true }
        update(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard overPanel(info) else {
            if state.isDropTargeted { dropExited(info: info) }
            return DropProposal(operation: .forbidden)
        }
        if !state.isDropTargeted { dropEntered(info: info) }
        update(info)
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        state.isDropTargeted = false
        state.hoveredDropAction = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        guard overPanel(info) else { return false }
        let action = state.fileDragActive ? (state.hoveredDropAction ?? .shelf) : .shelf
        state.isDropTargeted = false
        state.hoveredDropAction = nil
        state.fileDragActive = false
        FileActions.loadURLs(info.itemProviders(for: [.fileURL])) { urls in
            action.perform(urls, state: state, shelf: shelf)
        }
        return true
    }

    private func update(_ info: DropInfo) {
        guard state.fileDragActive else { return }
        let hit = state.dropFrames.first { $0.value.contains(info.location) }?.key
        if state.hoveredDropAction != hit { state.hoveredDropAction = hit }
    }
}
