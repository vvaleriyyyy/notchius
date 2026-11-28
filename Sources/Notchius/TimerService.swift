import AppKit

/// Помодоро и обычный таймер. Статистика за день хранится в UserDefaults.
final class TimerService: ObservableObject {
    enum Mode: String { case pomodoro, timer }

    enum Phase {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: "Фокус"
            case .shortBreak: "Перерыв"
            case .longBreak: "Длинный перерыв"
            }
        }

        var minutes: Int {
            switch self {
            case .focus: 25
            case .shortBreak: 5
            case .longBreak: 15
            }
        }
    }

    static let dailyGoal = 8
    static let cycle = 4
    static let presets = [1, 3, 5, 10, 15, 25, 30, 60]

    @Published private(set) var mode: Mode = .pomodoro
    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var total: TimeInterval = 25 * 60
    @Published private(set) var isRunning = false
    @Published private(set) var session = 1
    @Published private(set) var todaySessions = 0
    @Published private(set) var todayMinutes = 0
    @Published private(set) var timerMinutes = 5

    /// Вызывается, когда отсчёт закончился (текст для уведомления в панели).
    var onFinish: ((String) -> Void)?

    private var endDate: Date?
    private var ticker: Timer?
    private let defaults = UserDefaults.standard

    init() { loadToday() }

    /// Таймер идёт или стоит на паузе посреди отсчёта.
    var isActive: Bool { isRunning || remaining < total }
    var progress: Double { total > 0 ? 1 - remaining / total : 0 }

    var timeString: String {
        let s = Int(remaining.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    func setMode(_ m: Mode) {
        guard m != mode else { return }
        mode = m
        reset()
    }

    func setTimerMinutes(_ m: Int) {
        timerMinutes = min(max(m, 1), 180)
        if mode == .timer { reset() }
    }

    func toggle() { isRunning ? pause() : start() }

    func start() {
        guard !isRunning else { return }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func pause() {
        guard isRunning else { return }
        tick()
        stopTicker()
    }

    func reset() {
        stopTicker()
        total = TimeInterval((mode == .pomodoro ? phase.minutes : timerMinutes) * 60)
        remaining = total
    }

    /// Пропустить текущую фазу помодоро (без зачёта сессии).
    func skip() {
        guard mode == .pomodoro else { return }
        advance(counted: false)
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { finish() }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        isRunning = false
        endDate = nil
    }

    private func finish() {
        stopTicker()
        NSSound(named: "Glass")?.play()
        if mode == .timer {
            reset()
            onFinish?("Таймер завершён")
        } else {
            let wasFocus = phase == .focus
            advance(counted: true)
            onFinish?(wasFocus ? "Фокус завершён — перерыв" : "Перерыв окончен — за работу")
        }
    }

    private func advance(counted: Bool) {
        stopTicker()
        switch phase {
        case .focus:
            if counted {
                loadToday()
                todaySessions += 1
                todayMinutes += Phase.focus.minutes
                saveToday()
            }
            phase = session >= Self.cycle ? .longBreak : .shortBreak
        case .shortBreak:
            session += 1
            phase = .focus
        case .longBreak:
            session = 1
            phase = .focus
        }
        reset()
    }

    private static func dayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func loadToday() {
        guard defaults.string(forKey: "pomodoroDay") == Self.dayKey() else {
            todaySessions = 0
            todayMinutes = 0
            return
        }
        todaySessions = defaults.integer(forKey: "pomodoroSessions")
        todayMinutes = defaults.integer(forKey: "pomodoroMinutes")
    }

    private func saveToday() {
        defaults.set(Self.dayKey(), forKey: "pomodoroDay")
        defaults.set(todaySessions, forKey: "pomodoroSessions")
        defaults.set(todayMinutes, forKey: "pomodoroMinutes")
    }
}
