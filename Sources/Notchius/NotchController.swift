import AppKit
import Carbon
import Combine
import SwiftUI

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotchController {
    /// Окно чуть больше панели, чтобы поместилась тень.
    private func windowSize(for tab: Tab) -> CGSize {
        let o = NotchState.openSize(for: tab)
        return CGSize(width: o.width + 40, height: o.height + 28)
    }

    let state = NotchState()
    let music = MusicService()
    let shelf = ShelfStore()
    let clipboard = ClipboardService()
    let snippets = SnippetStore()
    let calendar = CalendarService()
    let screenshots = ScreenshotWatcher()
    let reminders = RemindersService()
    let notes = NotesStore()
    let timerService = TimerService()
    let agents = AgentsService()

    private let grabber = TextGrabber()
    private let preview = ShelfPreview.shared
    private var grabHotKey: HotKey?

    private let panel = NotchPanel()
    private var timer: Timer?
    private var enteredAt: Date?
    private var leftAt: Date?
    private var releasedAt: Date?
    private var tabSub: AnyCancellable?

    init() {
        let root = NotchRootView()
            .environmentObject(state)
            .environmentObject(music)
            .environmentObject(shelf)
            .environmentObject(clipboard)
            .environmentObject(snippets)
            .environmentObject(calendar)
            .environmentObject(screenshots)
            .environmentObject(reminders)
            .environmentObject(notes)
            .environmentObject(timerService)
            .environmentObject(agents)
        panel.contentView = NSHostingView(rootView: root)
        reposition()
        panel.orderFrontRegardless()

        // $tab срабатывает до смены значения. Если менять окно прямо тут, setFrame перерисует
        // SwiftUI со старой вкладкой и обновление потеряется — поэтому ждём следующего прохода.
        tabSub = state.$tab.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tab in self?.tabChanged(to: tab) }

        screenshots.onNew = { [weak self] url in
            guard let self else { return }
            self.shelf.add(url)
            guard self.state.isVisible(.shelf) else { return }
            self.open(tab: .shelf)
            self.state.peekUntil = Date().addingTimeInterval(2.5)
        }

        state.grabText = { [weak self] in self?.startTextGrab() }
        grabber.onResult = { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let text?):
                Pasteboard.copy(text)
                self.state.showNotchMessage("Текст скопирован")
            case .success(nil):
                self.state.showNotchMessage("Текст не найден", icon: "exclamationmark.circle.fill")
            case .failure(let error):
                self.state.showNotchMessage(error.message, icon: "exclamationmark.circle.fill")
            }
        }
        // ⌘⇧2 — «Текст с экрана» из любого приложения.
        grabHotKey = HotKey(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey), id: 1) { [weak self] in
            self?.startTextGrab()
        }

        timerService.onFinish = { [weak self] message in
            guard let self else { return }
            self.open(tab: .timer)
            self.state.peekUntil = Date().addingTimeInterval(4)
            self.state.flash(message)
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.reposition() }

        // Опрашиваем позицию курсора: так не нужен доступ к Универсальному доступу,
        // и наведение срабатывает даже во время перетаскивания файлов.
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // Пока открыто меню настроек, панель держим; после выбора пункта даём время увидеть результат.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.state.isMenuOpen = true
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.state.isMenuOpen = false
            if self.state.isOpen { self.state.peekUntil = Date().addingTimeInterval(1.5) }
        }

        // Клик в любом другом приложении сворачивает панель.
        // Глобальный монитор мыши не требует разрешения Универсального доступа.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.state.isOpen, !self.state.isPinned, !self.preview.containsMouse else { return }
            self.close()
        }
        // После просмотра клавиатура возвращается в панель — пробел снова откроет файл.
        preview.onClose = { [weak self] in
            guard let self, self.state.isOpen else { return }
            self.panel.makeKeyAndOrderFront(nil)
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let esc = event.keyCode == 53
        let space = event.keyCode == 49 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        // Открытый просмотр закрывается пробелом и Esc, а панель остаётся на месте.
        if preview.isVisible, esc || space {
            preview.close()
            panel.makeKeyAndOrderFront(nil)
            return true
        }
        guard state.isOpen else { return false }
        // Esc сворачивает панель (в форме заготовки Esc сначала отменяет редактирование).
        if esc, !state.isEditing {
            close()
            return true
        }
        // Пробел на полке — просмотр выбранных файлов, как в Finder; ничего не выбрано — всех.
        if space, state.tab == .shelf, !state.isEditing, !state.isTyping,
           !(panel.firstResponder is NSText), !shelf.items.isEmpty {
            preview.toggle(shelf.chosenURLs)
            return true
        }
        return false
    }

    private func startTextGrab() {
        if state.isOpen { close() }
        grabber.start()
    }

    private var screen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func reposition() {
        let s = screen
        let f = s.frame
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            state.notchSize = CGSize(width: f.width - l.width - r.width, height: s.safeAreaInsets.top)
        } else {
            // Экран без чёлки: рисуем небольшую «псевдо-чёлку» высотой со строку меню.
            state.notchSize = CGSize(width: 185, height: max(24, f.maxY - s.visibleFrame.maxY))
        }
        applyFrame(for: state.tab)
    }

    private func applyFrame(for tab: Tab) {
        let f = screen.frame
        let w = windowSize(for: tab)
        let frame = NSRect(x: f.midX - w.width / 2, y: f.maxY - w.height, width: w.width, height: w.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// Окно растёт сразу, чтобы анимация панели не обрезалась; уменьшается, когда анимация закончилась.
    private func tabChanged(to tab: Tab) {
        let new = windowSize(for: tab)
        if new.height >= panel.frame.height - 0.5 {
            applyFrame(for: tab)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.state.tab == tab else { return }
            self.applyFrame(for: tab)
        }
    }

    private func tick() {
        let p = NSEvent.mouseLocation
        let f = screen.frame
        let n = state.notchSize
        let now = Date()

        if !state.isOpen {
            let dragging = NSEvent.pressedMouseButtons & 1 != 0
            // Обычно реагирует вся ширина чёлки, но только её верхняя половина (курсор у края экрана):
            // так панель не открывается, когда мышь просто проходит мимо к меню.
            // При перетаскивании файлов — вся чёлка с запасом.
            let hotWidth = dragging ? n.width + 24 : n.width
            let hotHeight = dragging ? n.height + 4 : n.height / 2 + 2
            let hot = NSRect(x: f.midX - hotWidth / 2, y: f.maxY - hotHeight + 2,
                             width: hotWidth, height: hotHeight)
            guard hot.contains(p) else { enteredAt = nil; return }
            if enteredAt == nil { enteredAt = now }
            if now.timeIntervalSince(enteredAt!) > (dragging ? 0.12 : 0.18) {
                open(tab: nil)
            }
        } else {
            let o = state.openSize
            let area = NSRect(x: f.midX - o.width / 2, y: f.maxY - o.height, width: o.width, height: o.height + 8)
                .insetBy(dx: -24, dy: -24)
            if area.contains(p) {
                state.peekUntil = nil // пользователь навёл мышь — дальше обычное поведение
            }
            // Карточки «брось на действие» убираем чуть позже отпускания кнопки,
            // чтобы бросок успел дойти до карточки.
            if state.fileDragActive, NSEvent.pressedMouseButtons & 1 == 0 {
                if releasedAt == nil { releasedAt = now }
                if now.timeIntervalSince(releasedAt!) > 0.4 { state.fileDragActive = false; releasedAt = nil }
            } else {
                releasedAt = nil
            }
            let hold = state.isDropTargeted || state.fileDragActive || state.isEditing || state.isTyping
                || state.isMenuOpen || state.isPinned || preview.isVisible
                || (state.peekUntil ?? .distantPast) > now
            if area.contains(p) || hold {
                leftAt = nil
                return
            }
            if leftAt == nil { leftAt = now }
            if now.timeIntervalSince(leftAt!) > 0.35 { close() }
        }
    }

    private func open(tab: Tab?) {
        enteredAt = nil
        leftAt = nil
        if let tab, state.isVisible(tab) { state.tab = tab }
        state.isOpen = true
        panel.ignoresMouseEvents = false
        // На полке сразу берём клавиатуру, чтобы пробел открыл отмеченные файлы без лишнего клика.
        // Фокус вернётся предыдущему приложению, когда панель свернётся (см. close()).
        if state.tab == .shelf, !shelf.items.isEmpty {
            panel.makeKeyAndOrderFront(nil)
        }
        music.poll()
        calendar.refresh()
        reminders.refresh()
    }

    private func close() {
        preview.close()
        leftAt = nil
        state.isOpen = false
        state.isEditing = false
        state.peekUntil = nil
        state.isMenuOpen = false
        state.isTyping = false
        state.isPinned = false
        state.fileDragActive = false
        panel.ignoresMouseEvents = true
        // Возвращаем клавиатуру активному приложению, если панель забрала фокус, —
        // уже после анимации, чтобы не оборвать её.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.state.isOpen else { return }
            if self.panel.isKeyWindow {
                self.panel.orderOut(nil)
                self.panel.orderFrontRegardless()
            }
            // Просмотр активировал приложение — отдаём фокус тому, кто был до нас.
            if NSApp.isActive { NSApp.deactivate() }
        }
    }
}
