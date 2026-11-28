import SwiftUI

struct TasksView: View {
    @EnvironmentObject var reminders: RemindersService
    @EnvironmentObject var state: NotchState
    @State private var text = ""
    @State private var due: RemindersService.Due = .none
    @FocusState private var inputFocused: Bool

    var body: some View {
        switch reminders.access {
        case .unknown:
            VStack(spacing: 8) {
                EmptyHint(icon: "checklist", title: "Задачи из «Напоминаний»",
                          subtitle: "Синхронизируются с iPhone, данные остаются у Apple")
                Button("Разрешить доступ к Напоминаниям") { reminders.requestAccess() }
                    .font(.system(size: 11))
            }
        case .denied:
            VStack(spacing: 8) {
                EmptyHint(icon: "checklist", title: "Нет доступа к Напоминаниям")
                Button("Открыть настройки") { reminders.openSettings() }
                    .font(.system(size: 11))
            }
        case .granted:
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                TextField("Что нужно сделать?", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($inputFocused)
                    .onSubmit(add)
                ForEach(RemindersService.Due.allCases, id: \.self) { d in
                    Button(d.title) { due = d }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(due == d ? Theme.hover : .clear))
                        .foregroundStyle(due == d ? .white : Theme.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.faint))

            if let error = reminders.error {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
            }

            if reminders.tasks.isEmpty {
                EmptyHint(icon: "checkmark.circle", title: "Все задачи выполнены")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(reminders.tasks) { TaskRow(task: $0) }
                    }
                }
            }

            Button("Открыть Напоминания") { reminders.openRemindersApp() }
                .buttonStyle(HoverButtonStyle())
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
        }
        .onChange(of: inputFocused) { _, focused in state.isTyping = focused }
        .onDisappear { state.isTyping = false }
    }

    private func add() {
        reminders.add(text, due: due)
        text = ""
    }
}

private struct TaskRow: View {
    let task: TaskItem
    @EnvironmentObject var reminders: RemindersService
    @State private var hover = false
    @State private var done = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { done = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { reminders.complete(task) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(done ? .green : Theme.secondary)
            }
            .buttonStyle(.plain)
            Text(task.title)
                .font(.system(size: 12))
                .strikethrough(done)
                .lineLimit(1)
            Spacer(minLength: 6)
            if let due = task.due {
                Text(Self.format(due))
                    .font(.system(size: 10))
                    .foregroundStyle(Calendar.current.startOfDay(for: Date()) > due ? .red : Theme.secondary)
            }
            if hover {
                IconButton(systemName: "xmark", size: 9, help: "Удалить") { reminders.delete(task) }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(hover ? Theme.hover : .clear))
        .onHover { hover = $0 }
    }

    static func format(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Сегодня" }
        if cal.isDateInTomorrow(d) { return "Завтра" }
        if cal.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM"
        return f.string(from: d)
    }
}
