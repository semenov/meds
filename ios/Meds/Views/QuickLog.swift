import SwiftUI

/// "Tick what was taken, tap Записать": chips for the profile's regular meds (any
/// combination, one or several), sets as shortcuts that tick several at once, the time
/// right here (entries are often made late), and the full editor one tap away for doses
/// and notes.
struct QuickLog: View {
    @Environment(Store.self) private var store
    let profileID: String
    let openEditor: (Draft) -> Void
    let onSaved: ([Entry]) -> Void

    @State private var selected: [Med] = []
    @State private var minutesAgo: Double = 0
    @State private var exact: Date?        // a time picked in the date picker
    @State private var pickingTime = false

    var body: some View {
        let meds = store.regularMeds(for: profileID)
        let sets = store.medSets(for: profileID)
        VStack(alignment: .leading, spacing: 12) {
            if !sets.isEmpty {
                VStack(spacing: 8) {
                    ForEach(sets) { set in SetRow(set: set, profileID: profileID, on: isSelected(set)) { toggle(set) } }
                }
            }
            FlowLayout(hSpacing: 8, vSpacing: 8) {
                ForEach(meds, id: \.name) { m in
                    MedChip(med: m, on: selected.contains { $0.name == m.name }) { toggle(m) }
                        .contextMenu {
                            Button("Убрать из быстрых", systemImage: "eye.slash") {
                                selected.removeAll { $0.name == m.name }
                                store.hide(Preset(meds: [m]), for: profileID)
                            }
                        }
                }
                Button { openEditor(draft) } label: {
                    // Not a Label: inside a List it drops its title in a flow layout.
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.caption.weight(.bold))
                        Text(meds.isEmpty ? "Добавить лекарство" : "Другое")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quick:other")
            }

            if selected.isEmpty {
                if !meds.isEmpty {
                    Text("Отметь, что принято, — можно сразу несколько.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Divider()
                timeRow
                HStack(spacing: 8) {
                    // Edit before saving: doses, note, exact time.
                    Button { openEditor(draft) } label: {
                        // Not a Label: inside a List it puts the icon in a wide column.
                        HStack(spacing: 6) {
                            Image(systemName: "pencil")
                            Text("Изменить")
                        }
                        .font(.headline)
                        .padding(.horizontal, 4)
                        .frame(maxHeight: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .accessibilityLabel("Изменить дозы и заметку")
                    .accessibilityIdentifier("quick:details")
                    Button(action: save) {
                        Text("Записать · \(timeLabel)")
                            .font(.headline)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .accessibilityIdentifier("quick:save")
                }
                .frame(height: 50)
            }
        }
        .animation(.snappy(duration: 0.2), value: selected.isEmpty)
        .onChange(of: profileID) { reset() }
    }

    // MARK: Time

    private static let offsets: [(String, Double)] = [("Сейчас", 0), ("−15 мин", 15), ("−30 мин", 30), ("−1 ч", 60), ("−2 ч", 120), ("−3 ч", 180), ("−5 ч", 300), ("−8 ч", 480)]

    private var timeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.offsets, id: \.0) { title, m in
                        let on = exact == nil && minutesAgo == m
                        Button(title) { exact = nil; minutesAgo = m; pickingTime = false }
                            .font(.subheadline.weight(on ? .semibold : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(on ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                            .foregroundStyle(on ? Color.accentColor : .primary)
                            .buttonStyle(.plain)
                    }
                    Button { pickingTime.toggle(); if exact == nil { exact = takenAt } } label: {
                        Label("Точно", systemImage: "clock")
                            .font(.subheadline.weight(exact != nil ? .semibold : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(exact != nil ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                            .foregroundStyle(exact != nil ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            if pickingTime {
                DatePicker("Время приёма", selection: Binding(get: { exact ?? .now }, set: { exact = $0 }),
                           in: ...Date.now.addingTimeInterval(3600))
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .font(.subheadline)
            }
        }
    }

    private var takenAt: Date { exact ?? Date.now.addingTimeInterval(-minutesAgo * 60) }

    private var timeLabel: String {
        if exact == nil && minutesAgo == 0 { return "сейчас" }
        let t = takenAt
        let hm = t.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        if Calendar.current.isDateInToday(t) { return "в \(hm)" }
        if Calendar.current.isDateInYesterday(t) { return "вчера в \(hm)" }
        return t.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU"))) + " в \(hm)"
    }

    // MARK: Selection

    private var draft: Draft {
        var d = Draft(profileID: profileID, meds: selected)
        d.takenAt = takenAt
        return d
    }

    private func toggle(_ m: Med) {
        if let i = selected.firstIndex(where: { $0.name == m.name }) { selected.remove(at: i) } else { selected.append(m) }
    }

    private func isSelected(_ set: Store.MedSet) -> Bool {
        Set(selected.map { $0.name.lowercased() }) == Set(set.preset.meds.map { $0.name.lowercased() })
    }

    /// A set ticks exactly its meds; tapping it again clears them.
    private func toggle(_ set: Store.MedSet) {
        selected = isSelected(set) ? [] : set.preset.meds
    }

    private func save() {
        let saved = store.save(draft)
        reset()
        onSaved(saved)
    }

    private func reset() {
        selected = []
        minutesAgo = 0
        exact = nil
        pickingTime = false
    }
}

private struct MedChip: View {
    let med: Med
    let on: Bool
    let action: () -> Void

    var body: some View {
        let sw = PillColor.swatch(med.name)
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? sw.text : sw.ink)
                Text(med.name).font(.subheadline.weight(.semibold))
                if !med.dose.isEmpty {
                    Text(med.dose).font(.caption.weight(.medium)).opacity(0.75)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background {
                if on { Capsule().fill(sw.cardGradient) } else { Capsule().fill(sw.ink.opacity(0.14)) }
            }
            .foregroundStyle(on ? sw.text : Color.primary)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("med:" + med.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}

private struct SetRow: View {
    @Environment(Store.self) private var store
    let set: Store.MedSet
    let profileID: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: set.symbol)
                    .font(.title3)
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(set.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(set.preset.meds.map(\.name).joined(separator: ", "))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(on ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(on ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("set:" + set.preset.meds.map(\.name).joined(separator: "+"))
        .contextMenu {
            Button("Скрыть набор", systemImage: "eye.slash") { store.hide(set.preset, for: profileID) }
        }
    }
}

/// Lays children out left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var hSpacing: CGFloat = 8
    var vSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            for (i, x) in zip(row.indices, row.xs) {
                let h = subviews[i].sizeThatFits(.unspecified).height
                subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y + (row.height - h) / 2), proposal: .unspecified)
            }
        }
    }

    private struct Row { var indices: [Int] = []; var xs: [CGFloat] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, v) in subviews.enumerated() {
            let size = v.sizeThatFits(.unspecified)
            var r = rows[rows.count - 1]
            if !r.indices.isEmpty && r.width + hSpacing + size.width > width {
                rows.append(Row(y: r.y + r.height + vSpacing))
                r = rows[rows.count - 1]
            }
            let x = r.indices.isEmpty ? 0 : r.width + hSpacing
            r.indices.append(i); r.xs.append(x)
            r.width = x + size.width
            r.height = max(r.height, size.height)
            rows[rows.count - 1] = r
        }
        return rows
    }
}
