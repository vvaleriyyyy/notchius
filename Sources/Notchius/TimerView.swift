import SwiftUI

struct TimerView: View {
    @EnvironmentObject var timer: TimerService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: Binding(get: { timer.mode }, set: { timer.setMode($0) })) {
                Text("Помодоро").tag(TimerService.Mode.pomodoro)
                Text("Таймер").tag(TimerService.Mode.timer)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)

            HStack(alignment: .center, spacing: 22) {
                ring
                VStack(alignment: .leading, spacing: 10) {
                    if timer.mode == .pomodoro { todayCard } else { presets }
                    controls
                }
            }
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 5)
            Circle()
                .trim(from: 0, to: timer.progress)
                .stroke(timer.phase == .focus || timer.mode == .timer ? Color.white : Color.green,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: timer.progress)
            VStack(spacing: 2) {
                Text(timer.timeString)
                    .font(.system(size: 24, weight: .medium))
                    .monospacedDigit()
                Text(timer.mode == .pomodoro ? timer.phase.title : "Таймер")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 112, height: 112)
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("СЕГОДНЯ").font(.system(size: 9, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.secondary)
                Spacer()
                Label("\(timer.todayMinutes) мин", systemImage: "hourglass")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(timer.todaySessions)").font(.system(size: 20, weight: .semibold))
                Text("/ \(TimerService.dailyGoal) сессий").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                Spacer()
                Text("Сессия \(timer.session) из \(TimerService.cycle)")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 4) {
                ForEach(0..<TimerService.dailyGoal, id: \.self) { i in
                    Circle()
                        .fill(i < timer.todaySessions ? Color.white : Color.white.opacity(0.18))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.faint))
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(TimerService.presets, id: \.self) { m in
                    Button("\(m)") { timer.setTimerMinutes(m) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 30, height: 22)
                        .background(Capsule().fill(timer.timerMinutes == m ? Color.white : Theme.faint))
                        .foregroundStyle(timer.timerMinutes == m ? .black : .white)
                        .disabled(timer.isRunning)
                }
            }
            HStack(spacing: 8) {
                IconButton(systemName: "minus", size: 10, help: "−1 мин") { timer.setTimerMinutes(timer.timerMinutes - 1) }
                Text("\(timer.timerMinutes) мин").font(.system(size: 12, weight: .medium)).monospacedDigit()
                IconButton(systemName: "plus", size: 10, help: "+1 мин") { timer.setTimerMinutes(timer.timerMinutes + 1) }
            }
            .disabled(timer.isRunning)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: timer.toggle) {
                Label(primaryTitle, systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.white.opacity(timer.isRunning ? 0.14 : 0.9)))
                    .foregroundStyle(timer.isRunning ? .white : .black)
            }
            .buttonStyle(.plain)
            IconButton(systemName: "arrow.counterclockwise", size: 11, help: "Сбросить") { timer.reset() }
            if timer.mode == .pomodoro {
                IconButton(systemName: "forward.end.fill", size: 11, help: "Пропустить фазу") { timer.skip() }
            }
        }
    }

    private var primaryTitle: String {
        if timer.isRunning { return "Пауза" }
        if timer.remaining < timer.total { return "Продолжить" }
        if timer.mode == .timer { return "Старт" }
        return timer.phase == .focus ? "Начать фокус" : "Начать перерыв"
    }
}
