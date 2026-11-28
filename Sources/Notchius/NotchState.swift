import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case music, shelf, clipboard, snippets, calendar, tasks, notes, timer, agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "МУЗЫКА"
        case .shelf: "ПОЛКА"
        case .clipboard: "БУФЕР"
        case .snippets: "ЗАГОТОВКИ"
        case .calendar: "КАЛЕНДАРЬ"
        case .tasks: "ЗАДАЧИ"
        case .notes: "ЗАМЕТКИ"
        case .timer: "ТАЙМЕР"
        case .agents: "АГЕНТЫ"
        }
    }

    var name: String {
        switch self {
        case .music: "Музыка"
        case .shelf: "Полка"
        case .clipboard: "Буфер"
        case .snippets: "Заготовки"
        case .calendar: "Календарь"
        case .tasks: "Задачи"
        case .notes: "Заметки"
        case .timer: "Таймер"
        case .agents: "Агенты"
        }
    }

    var icon: String {
        switch self {
        case .music: "music.note"
        case .shelf: "tray.full"
        case .clipboard: "doc.on.clipboard"
        case .snippets: "pin"
        case .calendar: "calendar"
        case .tasks: "checklist"
        case .notes: "note.text"
        case .timer: "timer"
        case .agents: "point.3.connected.trianglepath.dotted"
        }
    }
}

final class NotchState: ObservableObject {
    @Published var isOpen = false
    @Published var tab: Tab = .music
    /// Размер открытой панели зависит от вкладки: «Агенты» выше остальных.
    var openSize: CGSize { Self.openSize(for: tab) }
    static func openSize(for tab: Tab) -> CGSize { CGSize(width: 660, height: tab == .agents ? 420 : 220) }
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var isDropTargeted = false
    /// Не закрывать панель, пока пользователь что-то редактирует.
    @Published var isEditing = false
    @Published var toast: String?
    /// Какие кнопки показывать на боковой панели и в каком порядке (меню «…», перетаскивание).
    @Published private(set) var visibleTabs: [Tab]
    /// До этого момента панель не сворачивается сама (показ нового скриншота).
    var peekUntil: Date?
    /// Открыто меню «…» (или его подменю) — панель не сворачиваем.
    var isMenuOpen = false
    /// Фокус в поле ввода (заметка, задача): уход мыши не сворачивает, Esc и клик снаружи — да.
    var isTyping = false
    /// Панель закреплена кнопкой-булавкой.
    @Published var isPinned = false
    /// К панели тащат файлы — показываем «брось на действие».
    @Published var fileDragActive = false
    /// Тащим файлы с собственной полки — карточки действий не показываем.
    var internalDrag = false
    /// Кнопка вкладки, которую сейчас перетаскивают (общая для обеих колонок).
    @Published var draggingTab: Tab?
    /// Рамки кнопок вкладок в координатах панели — чтобы понять, над какой кнопкой тащат.
    var tabFrames: [Tab: CGRect] = [:]
    /// Карточка «брось на действие» под курсором и рамки карточек (для подсветки и броска).
    @Published var hoveredDropAction: DropAction?
    var dropFrames: [DropAction: CGRect] = [:]
    /// Короткое сообщение в свёрнутой чёлке («Текст скопирован»).
    @Published private(set) var notchMessage: (icon: String, text: String)?
    private var messageWork: DispatchWorkItem?

    /// Запуск «Текст с экрана» (выставляет контроллер).
    var grabText: () -> Void = {}

    func showNotchMessage(_ text: String, icon: String = "checkmark.circle.fill") {
        notchMessage = (icon, text)
        messageWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.notchMessage = nil }
        messageWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    private var toastWork: DispatchWorkItem?
    private static let visibleTabsKey = "visibleTabs"
    private static let knownTabsKey = "knownTabs"

    init() {
        let d = UserDefaults.standard
        let saved = d.stringArray(forKey: Self.visibleTabsKey)?.compactMap(Tab.init(rawValue:))
        var tabs = (saved?.isEmpty == false) ? saved! : Tab.allCases
        // Новые вкладки из обновлений сразу появляются в конце списка.
        let oldDefault: [Tab] = [.music, .shelf, .clipboard, .snippets, .calendar]
        let known = d.stringArray(forKey: Self.knownTabsKey)?.compactMap(Tab.init(rawValue:))
            ?? (saved == nil ? Tab.allCases : oldDefault)
        tabs += Tab.allCases.filter { !known.contains($0) && !tabs.contains($0) }
        visibleTabs = tabs
        tab = tabs[0]
        d.set(Tab.allCases.map(\.rawValue), forKey: Self.knownTabsKey)
        d.set(tabs.map(\.rawValue), forKey: Self.visibleTabsKey)
    }

    func isVisible(_ t: Tab) -> Bool { visibleTabs.contains(t) }

    /// Включает/выключает кнопку. Последнюю оставшуюся выключить нельзя.
    func setVisible(_ t: Tab, _ on: Bool) {
        if on {
            guard !isVisible(t) else { return }
            visibleTabs.append(t)
        } else {
            guard visibleTabs.count > 1 else { return }
            visibleTabs.removeAll { $0 == t }
        }
        saveTabs()
        if !isVisible(tab) { tab = visibleTabs[0] }
    }

    /// Ставит кнопку `t` на место кнопки `target`.
    func move(_ t: Tab, to target: Tab) {
        guard t != target, let from = visibleTabs.firstIndex(of: t),
              let to = visibleTabs.firstIndex(of: target) else { return }
        visibleTabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        saveTabs()
    }

    private func saveTabs() {
        UserDefaults.standard.set(visibleTabs.map(\.rawValue), forKey: Self.visibleTabsKey)
    }

    func flash(_ text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }
}
