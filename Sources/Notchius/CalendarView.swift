import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var calendar: CalendarService
    @State private var adding = false

    var body: some View {
        switch calendar.access {
        case .unknown:
            VStack(spacing: 8) {
                EmptyHint(icon: "calendar", title: "Покажу календарь и встречи",
                          subtitle: "Данные читаются только на этом Mac")
                Button("Разрешить доступ к календарю") { calendar.requestAccess() }
                    .font(.system(size: 11))
            }
        case .denied:
            VStack(spacing: 8) {
                EmptyHint(icon: "calendar.badge.exclamationmark", title: "Нет доступа к календарю")
                Button("Открыть настройки") { calendar.openSettings() }
                    .font(.system(size: 11))
            }
        case .granted:
            HStack(alignment: .top, spacing: 18) {
                MonthGrid()
                    .frame(width: 230)
                VStack(alignment: .leading, spacing: 8) {
                    Text(Fmt.day(calendar.selectedDay))
                        .font(.system(size: 13, weight: .semibold))
                    if adding {
                        AddEventForm(day: calendar.selectedDay) { adding = false }
                    } else {
                        dayEvents
                        Spacer(minLength: 0)
                        HStack {
                            if let error = calendar.error {
                                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                            }
                            Spacer()
                            Button { adding = true } label: {
                                Label("Добавить событие", systemImage: "plus")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .frame(height: 24)
                                    .background(Capsule().fill(Theme.hover))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .onChange(of: calendar.selectedDay) { _, _ in adding = false }
        }
    }

    @ViewBuilder
    private var dayEvents: some View {
        let events = calendar.events(on: calendar.selectedDay)
        if events.isEmpty {
            Text("Событий нет").font(.system(size: 11)).foregroundStyle(Theme.secondary)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(events) { e in
                        HStack(spacing: 8) {
                            Circle().fill(Color(nsColor: e.color ?? .systemBlue)).frame(width: 6, height: 6)
                            Text(e.isAllDay ? "весь день" : "\(Fmt.time(e.start))–\(Fmt.time(e.end))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Theme.secondary)
                            Text(e.title).font(.system(size: 12)).lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

private struct MonthGrid: View {
    @EnvironmentObject var calendar: CalendarService
    private let cal = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                IconButton(systemName: "chevron.left", size: 9, help: "Предыдущий месяц") { calendar.shiftMonth(-1) }
                Spacer()
                Button(Fmt.month(calendar.month)) { calendar.goToday() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .help("К сегодняшнему дню")
                Spacer()
                IconButton(systemName: "chevron.right", size: 9, help: "Следующий месяц") { calendar.shiftMonth(1) }
            }
            .frame(height: 18)
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"], id: \.self) {
                    Text($0).font(.system(size: 9)).foregroundStyle(Theme.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 19) }
                }
            }
        }
    }

    /// Дни месяца с пустыми клетками в начале (неделя с понедельника).
    private var cells: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: calendar.month) else { return [] }
        let weekday = cal.component(.weekday, from: calendar.month) // 1 = вс
        let lead = (weekday + 5) % 7
        let days = range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: calendar.month) }
        return Array(repeating: nil, count: lead) + days
    }

    private func cell(_ day: Date) -> some View {
        let selected = cal.isDate(day, inSameDayAs: calendar.selectedDay)
        let today = cal.isDateInToday(day)
        let hasEvents = !calendar.events(on: day).isEmpty
        return Button {
            calendar.selectedDay = day
        } label: {
            Text("\(cal.component(.day, from: day))")
                .font(.system(size: 11, weight: today || selected ? .semibold : .regular))
                .monospacedDigit()
                .frame(width: 26, height: 19)
                .foregroundStyle(selected ? .black : .white)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.white : .clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(today && !selected ? Color.white.opacity(0.6) : .clear, lineWidth: 1)
                )
                .overlay(alignment: .bottom) {
                    if hasEvents && !selected {
                        Circle().fill(Color.accentColor).frame(width: 3, height: 3).offset(y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AddEventForm: View {
    let day: Date
    let onDone: () -> Void
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var state: NotchState
    @State private var title = ""
    @State private var start: Date
    @State private var minutes = 60

    init(day: Date, onDone: @escaping () -> Void) {
        self.day = day
        self.onDone = onDone
        // По умолчанию — ближайший целый час сегодня или 10:00 в другой день.
        let cal = Calendar.current
        let hour = cal.isDateInToday(day) ? min(cal.component(.hour, from: Date()) + 1, 23) : 10
        _start = State(initialValue: cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Название события", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.faint))
            HStack(spacing: 10) {
                DatePicker("Начало", selection: $start, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.stepperField)
                    .font(.system(size: 11))
                Picker("Длится", selection: $minutes) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                        Text(m < 60 ? "\(m) мин" : m % 60 == 0 ? "\(m / 60) ч" : "1,5 ч").tag(m)
                    }
                }
                .font(.system(size: 11))
                .fixedSize()
            }
            HStack {
                Spacer()
                Button("Отмена", action: onDone)
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    if calendar.addEvent(title: title, start: start, minutes: minutes) { onDone() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .font(.system(size: 11))
        }
        .onAppear { state.isEditing = true }
        .onDisappear { state.isEditing = false }
    }
}

enum Fmt {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = format
        return f
    }

    private static let dayF = formatter("EEEE, d MMMM")
    private static let monthF = formatter("LLLL yyyy")
    private static let timeF = formatter("HH:mm")

    static func day(_ d: Date) -> String { dayF.string(from: d).capitalizedFirst }
    static func month(_ d: Date) -> String { monthF.string(from: d).capitalizedFirst }
    static func time(_ d: Date) -> String { timeF.string(from: d) }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
