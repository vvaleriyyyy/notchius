import SwiftUI

struct ClipboardView: View {
    @EnvironmentObject var clipboard: ClipboardService
    @EnvironmentObject var state: NotchState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(clipboard.paused ? "Запись на паузе" : "Только в памяти · пароли не сохраняются")
                    .font(.system(size: 10))
                    .foregroundStyle(clipboard.paused ? .orange : Theme.secondary)
                Spacer()
                Button(clipboard.paused ? "Продолжить" : "Пауза") { clipboard.paused.toggle() }
                if !clipboard.items.isEmpty {
                    Button("Очистить") { clipboard.clear() }
                }
            }
            .font(.system(size: 11))
            .buttonStyle(HoverButtonStyle())

            if clipboard.items.isEmpty {
                EmptyHint(icon: "doc.on.clipboard", title: "История пуста",
                          subtitle: "Скопируйте текст — он появится здесь")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(clipboard.items) { item in
                            ClipRow(item: item)
                        }
                    }
                }
            }
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    @EnvironmentObject var clipboard: ClipboardService
    @EnvironmentObject var state: NotchState
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Text(item.text.replacingOccurrences(of: "\n", with: " ⏎ "))
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if hover {
                IconButton(systemName: "xmark", size: 9, help: "Удалить") { clipboard.remove(item) }
            } else {
                Text(item.date, style: .time)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            clipboard.copy(item)
            state.flash("Скопировано")
        }
    }
}
