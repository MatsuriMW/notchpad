import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Preset pill selector with an optional inline custom day-count editor.
/// Uses an inline field instead of a popover so non-activating notch panels stay open during typing.
struct DayRangePicker: View {
    let presets: [Int]
    @Binding var selection: Int
    let accent: Color
    var model: AppModel? = nil
    var allowCustom = false
    var customRange: ClosedRange<Int> = DayRangePolicy.calendar.allowedRange

    @State private var editingCustom = false
    @State private var draft = ""
    @State private var fieldID = UUID()
    @FocusState private var focused: Bool

    private var isCustomActive: Bool {
        !presets.contains(selection)
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(presets, id: \.self) { days in
                let on = !editingCustom && selection == days
                Button {
                    cancelEdit()
                    selection = days
                } label: {
                    Text(days == 1 ? L.s("今天", "Today") : L.s("\(days)天", "\(days)d"))
                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.black : Theme.dim)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(on ? accent : Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if allowCustom {
                if editingCustom {
                    HStack(spacing: 3) {
                        TextField("", text: $draft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .multilineTextAlignment(.center)
                            .frame(width: 30)
                            .focused($focused)
                            .onSubmit(commitEdit)
                            .onChange(of: focused) { _, f in
                                model?.setFieldFocused(fieldID, f)
                            }
                            .onAppear {
                                DispatchQueue.main.async { focused = true }
                            }
                            .onDisappear {
                                model?.setFieldFocused(fieldID, false)
                            }

                        Text(L.s("天", "d"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.dim)

                        Button(action: commitEdit) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Color.black)
                                .frame(width: 15, height: 15)
                                .background(Circle().fill(accent))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button(action: cancelEdit) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.dim)
                                .frame(width: 14, height: 15)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 3)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.45))
                            .overlay(Capsule().strokeBorder(accent.opacity(0.65), lineWidth: 1))
                    )
                } else {
                    Button {
                        draft = "\(selection)"
                        model?.makeKey()
                        withAnimation(.easeOut(duration: 0.14)) {
                            editingCustom = true
                        }
                    } label: {
                        Text(isCustomActive ? L.s("\(selection)天", "\(selection)d") : L.s("自定义", "Custom"))
                            .font(.system(size: 10.5, weight: isCustomActive ? .semibold : .regular))
                            .foregroundStyle(isCustomActive ? Color.black : Theme.dim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(isCustomActive ? accent : Theme.field))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("自定义天数范围（\(customRange.lowerBound)–\(customRange.upperBound) 天）",
                              "Custom day range (\(customRange.lowerBound)–\(customRange.upperBound)d)"))
                }
            }
        }
    }

    private func commitEdit() {
        let digits = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(digits) {
            selection = min(max(value, customRange.lowerBound), customRange.upperBound)
        }
        cancelEdit()
    }

    private func cancelEdit() {
        focused = false
        model?.setFieldFocused(fieldID, false)
        if editingCustom {
            withAnimation(.easeOut(duration: 0.12)) {
                editingCustom = false
            }
        }
    }
}

/// Subtle caption rendered beside `DayRangePicker` only when missing recent diaries triggered backward fill.
struct DiaryBackfillBadge: View {
    let window: DiaryLookbackWindow?
    let requestedDays: Int
    let source: DiarySourceConfig

    var body: some View {
        if let window, window.isBackfilled, window.requestedDays == max(1, requestedDays) {
            let start = Fmt.shortMonthDay.string(from: window.oldestLogicalDay)
            let end = Fmt.shortMonthDay.string(from: window.logicalToday)
            Text("\(start)–\(end)")
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Theme.field.opacity(0.75)))
                .lineLimit(1)
                .fixedSize()
                .help(source.isObsidian
                      ? L.s("最近有未创建的日记，已自动倒推补齐 \(window.matchedDays.count) 份已创建日记（\(start)–\(end)）",
                            "Recent diary missing — backfilled \(window.matchedDays.count) existing file(s) (\(start)–\(end))")
                      : L.s("最近有未创建的备忘录，已自动倒推补齐 \(window.matchedDays.count) 份已创建笔记（\(start)–\(end)）",
                            "Recent note missing — backfilled \(window.matchedDays.count) existing note(s) (\(start)–\(end))"))
        }
    }
}
