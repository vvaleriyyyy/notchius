import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Theme {
    static let secondary = Color.white.opacity(0.5)
    static let faint = Color.white.opacity(0.08)
    static let hover = Color.white.opacity(0.12)
}

struct NotchRootView: View {
    static let space = "notchRoot"

    @EnvironmentObject var state: NotchState
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var timer: TimerService

    /// Пока идёт таймер, свёрнутая чёлка чуть шире и показывает оставшееся время.
    private var showsTimer: Bool { !state.isOpen && timer.isActive && state.notchMessage == nil }
    private var message: (icon: String, text: String)? { state.isOpen ? nil : state.notchMessage }

    var body: some View {
        let open = state.isOpen
        let extra: CGFloat = message != nil ? 2 * 120 : showsTimer ? 2 * 62 : 0
        let closedSize = CGSize(width: state.notchSize.width + extra, height: state.notchSize.height)
        let size = open ? state.openSize : closedSize
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: open ? 24 : 10,
                                           bottomTrailingRadius: open ? 24 : 10,
                                           style: .continuous)
        // Содержимое всегда свёрстано в полный размер и не перестраивается при анимации:
        // чёрная форма плавно «втягивается» в чёлку и прячет его, как Dynamic Island.
        ZStack(alignment: .top) {
            shape
                .fill(Color.black)
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 14, y: 6)
            if let message {
                HStack {
                    Image(systemName: message.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(message.icon.contains("exclamation") ? .orange : .green)
                    Spacer()
                    Text(message.text)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .frame(width: closedSize.width, height: closedSize.height)
                .transition(.opacity)
            } else if showsTimer {
                HStack {
                    Image(systemName: timer.isRunning ? "timer" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(timer.mode == .pomodoro && timer.phase != .focus ? .green : .orange)
                    Spacer()
                    Text(timer.timeString)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .frame(width: closedSize.width, height: closedSize.height)
                .transition(.opacity)
            }
            PanelContent()
                .frame(width: state.openSize.width, height: state.openSize.height,
                       alignment: .top)
                .opacity(open ? 1 : 0)
                .blur(radius: open ? 0 : 8)
                .scaleEffect(open ? 1 : 0.94, anchor: .top)
                .animation(open ? .easeOut(duration: 0.28).delay(0.06) : .easeIn(duration: 0.14), value: open)
                .mask(alignment: .top) {
                    shape.frame(width: size.width, height: size.height)
                }
                .allowsHitTesting(open)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Открытие — с лёгкой пружиной, закрытие — мягко, без отскока.
        .animation(open ? .spring(response: 0.42, dampingFraction: 0.8)
                        : .spring(response: 0.34, dampingFraction: 1),
                   value: open)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: state.tab)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showsTimer)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: message?.text)
        .coordinateSpace(name: Self.space)
        .onDrop(of: [.fileURL], delegate: RootDropDelegate(state: state, shelf: shelf))
        .preferredColorScheme(.dark)
    }
}

private struct PanelContent: View {
    @EnvironmentObject var state: NotchState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: state.notchSize.height)
            HStack(alignment: .top, spacing: 14) {
                Sidebar(tabs: leftTabs)
                    .frame(height: sidebarHeight)
                Group {
                    if state.fileDragActive && !state.internalDrag {
                        DropActionsView()
                    } else {
                        switch state.tab {
                        case .music: MusicView()
                        case .shelf: ShelfView()
                        case .clipboard: ClipboardView()
                        case .snippets: SnippetsView()
                        case .calendar: CalendarView()
                        case .tasks: TasksView()
                        case .notes: NotesView()
                        case .timer: TimerView()
                        case .agents: AgentsView()
                        }
                    }
                }
                .id(state.fileDragActive && !state.internalDrag ? "drop" : state.tab.rawValue)
                .transition(.opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if !rightTabs.isEmpty {
                    Sidebar(tabs: rightTabs)
                        .frame(height: sidebarHeight)
                }
            }
            .animation(.easeInOut(duration: 0.16), value: state.tab)
            .animation(.easeInOut(duration: 0.16), value: state.fileDragActive)
            .padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
    }

    /// Колонки кнопок всегда высотой как у обычной панели — на высокой вкладке «Агенты» кнопки не съезжают.
    private var sidebarHeight: CGFloat {
        NotchState.openSize(for: .music).height - state.notchSize.height - 6 - 14
    }

    /// При 5+ кнопках делим их на две колонки по бокам, чтобы кнопки были крупнее.
    private var leftTabs: [Tab] {
        let tabs = state.visibleTabs
        return tabs.count <= 4 ? tabs : Array(tabs.prefix((tabs.count + 1) / 2))
    }

    private var rightTabs: [Tab] { Array(state.visibleTabs.dropFirst(leftTabs.count)) }

    private var header: some View {
        HStack {
            Text(state.fileDragActive && !state.internalDrag ? "БРОСЬ НА ДЕЙСТВИЕ" : state.tab.title)
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Theme.secondary)
            Spacer()
            if let toast = state.toast {
                Label(toast, systemImage: "checkmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
                    .transition(.opacity)
            }
            Button { state.grabText() } label: {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Текст с экрана (⌘⇧2)")
            Button { state.isPinned.toggle() } label: {
                Image(systemName: state.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(state.isPinned ? .white : Theme.secondary)
                    .rotationEffect(.degrees(45))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.isPinned ? "Открепить панель" : "Закрепить панель открытой")
            SettingsMenu()
        }
        .animation(.easeOut(duration: 0.15), value: state.toast)
    }
}

private struct Sidebar: View {
    let tabs: [Tab]
    @EnvironmentObject var state: NotchState

    var body: some View {
        GeometryReader { geo in
            let n = CGFloat(max(tabs.count, 1))
            let spacing: CGFloat = 6
            // Чем меньше кнопок, тем они крупнее (от 22 до 40 pt).
            let side = min(40, max(22, (geo.size.height - spacing * (n - 1)) / n))
            VStack(spacing: spacing) {
                ForEach(tabs) { tab in
                    button(tab, side: side)
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { state.tabFrames[tab] = g.frame(in: .named(NotchRootView.space)) }
                                .onChange(of: g.frame(in: .named(NotchRootView.space))) { _, f in state.tabFrames[tab] = f }
                        })
                        .scaleEffect(state.draggingTab == tab ? 1.12 : 1)
                        .zIndex(state.draggingTab == tab ? 1 : 0)
                        // Свой жест вместо onDrag: системный drag-and-drop в панели работает ненадёжно.
                        .gesture(
                            DragGesture(minimumDistance: 6, coordinateSpace: .named(NotchRootView.space))
                                .onChanged { g in
                                    if state.draggingTab != tab { state.draggingTab = tab }
                                    if let target = state.tabFrames.first(where: { $0.key != tab && $0.value.contains(g.location) })?.key {
                                        state.move(tab, to: target)
                                    }
                                }
                                .onEnded { _ in state.draggingTab = nil }
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height) // по центру по вертикали
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: state.visibleTabs)
        }
        .frame(width: 44)
    }

    @ViewBuilder
    private func tabIcon(_ tab: Tab, side: CGFloat) -> some View {
        if tab == .agents {
            RobotGlyph().frame(width: side * 0.56, height: side * 0.56)
        } else {
            Image(systemName: tab.icon)
                .font(.system(size: side * 0.46, weight: .medium))
        }
    }

    private func button(_ tab: Tab, side: CGFloat) -> some View {
        let selected = state.tab == tab
        return tabIcon(tab, side: side)
            .frame(width: side + 4, height: side)
            .foregroundStyle(selected ? .black : Theme.secondary)
            .background(
                RoundedRectangle(cornerRadius: side * 0.3, style: .continuous)
                    .fill(selected ? Color.white : .clear)
            )
            .contentShape(Rectangle())
            .onTapGesture { state.tab = tab }
            .help("\(tab.name) — перетащите, чтобы поменять порядок")
    }
}

private struct SettingsMenu: View {
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var screenshots: ScreenshotWatcher
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Menu {
            Menu("Кнопки на панели (порядок — перетаскиванием)") {
                ForEach(Tab.allCases) { tab in
                    Toggle(tab.name, isOn: Binding(
                        get: { state.isVisible(tab) },
                        set: { state.setVisible(tab, $0) }
                    ))
                    .disabled(state.isVisible(tab) && state.visibleTabs.count == 1)
                }
            }
            Divider()
            Toggle("Запускать при входе", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
            ))
            Divider()
            if let folder = screenshots.folder {
                Text("Скриншоты из «\(folder.lastPathComponent)» → на полку")
                Button("Сменить папку скриншотов…") { screenshots.chooseFolder() }
                Button("Не добавлять скриншоты") { screenshots.disable() }
            } else {
                Button("Добавлять скриншоты на полку…") { screenshots.chooseFolder() }
            }
            Divider()
            Button("Выйти из Notchius") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Кнопка-иконка, подсвечивается при наведении.
struct IconButton: View {
    let systemName: String
    var size: CGFloat = 12
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size + 16, height: size + 12)
                .background(Circle().fill(hover ? Theme.hover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct EmptyHint: View {
    let icon: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Theme.secondary)
            Text(title).font(.system(size: 13, weight: .medium))
            if let subtitle {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Значок робота для вкладки «Агенты» (в SF Symbols такого нет). Рисуется цветом foregroundStyle.
struct RobotGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let u = min(size.width, size.height) / 20
            let ox = (size.width - 20 * u) / 2, oy = (size.height - 20 * u) / 2
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: ox + x * u, y: oy + y * u, width: w * u, height: h * u)
            }
            let c = GraphicsContext.Shading.foreground
            // голова
            ctx.fill(Path(roundedRect: r(3, 6, 14, 12), cornerRadius: 3.5 * u, style: .continuous), with: c)
            // уши
            ctx.fill(Path(roundedRect: r(0.5, 10, 2, 4.5), cornerRadius: 1 * u), with: c)
            ctx.fill(Path(roundedRect: r(17.5, 10, 2, 4.5), cornerRadius: 1 * u), with: c)
            // антенна
            ctx.fill(Path(r(9.2, 3, 1.6, 3.5)), with: c)
            ctx.fill(Path(ellipseIn: r(8, 0.5, 4, 4)), with: c)
            // глаза вырезаны
            ctx.blendMode = .destinationOut
            ctx.fill(Path(ellipseIn: r(5.8, 9.8, 3, 3.4)), with: .color(.black))
            ctx.fill(Path(ellipseIn: r(11.2, 9.8, 3, 3.4)), with: .color(.black))
            ctx.fill(Path(roundedRect: r(7.5, 15, 5, 1.2), cornerRadius: 0.6 * u), with: .color(.black))
        }
    }
}
