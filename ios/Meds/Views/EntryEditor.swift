import SwiftUI

/// Adds or edits one intake: one or more meds given at the same moment.
struct EntryEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    @State private var newName = ""
    @FocusState private var addFocused: Bool

    private var isNew: Bool { draft.original.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                if store.profiles.count > 1 {
                    Section {
                        Picker("Кому", selection: $draft.profileID) {
                            ForEach(store.profiles) { p in Text("\(p.avatar) \(p.name)").tag(p.id) }
                        }
                    }
                }

                Section {
                    ForEach($draft.meds, id: \.name) { $m in
                        MedRow(med: $m, doses: store.knownDoses(for: draft.profileID, name: m.name))
                            .swipeActions {
                                Button("Убрать", systemImage: "trash", role: .destructive) {
                                    let name = m.name
                                    draft.meds.removeAll { $0.name == name }
                                }
                            }
                    }
                    HStack {
                        Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                        TextField(draft.meds.isEmpty ? "Название лекарства" : "Добавить ещё", text: $newName)
                            .focused($addFocused)
                            .accessibilityIdentifier("editor:add")
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit { add(newName) }
                    }
                    let names = suggestions
                    if !names.isEmpty {
                        Chips(items: names) { add($0) }
                    }
                } header: {
                    Text("Что")
                } footer: {
                    if !draft.meds.isEmpty {
                        Text(draft.meds.count > 1 ? "Всё это будет записано на одно время. Смахни лекарство влево, чтобы убрать его." : "Смахни лекарство влево, чтобы убрать его.")
                    }
                }

                Section {
                    TimeChips(date: $draft.takenAt)
                    DatePicker("Дата и время", selection: $draft.takenAt, in: ...Date.now.addingTimeInterval(3600))
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                } header: {
                    Text("Когда")
                } footer: {
                    if let warning = duplicateWarning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }

                Section("Заметка") {
                    TextField("необязательно", text: $draft.note, axis: .vertical)
                }

                if !isNew {
                    Section {
                        Button("Удалить запись", role: .destructive) {
                            store.delete(Intake(entries: draft.original))
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Новая запись" : "Изменить")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Записать" : "Сохранить") {
                        if !newName.trimmingCharacters(in: .whitespaces).isEmpty { add(newName) }
                        store.save(draft)
                        dismiss()
                    }
                    .bold()
                    .accessibilityIdentifier("editor:save")
                    .disabled(draft.meds.isEmpty && newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if draft.meds.isEmpty { addFocused = true } }
        }
    }

    private func add(_ raw: String) {
        let name = Store.medName(raw)
        newName = ""
        guard !name.isEmpty, !draft.meds.contains(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        draft.meds.append(Med(name: name, dose: store.lastDose(for: draft.profileID, name: name)))
    }

    private var suggestions: [String] {
        let chosen = Set(draft.meds.map { $0.name.lowercased() })
        let all = store.knownNames(for: draft.profileID).filter { !chosen.contains($0.lowercased()) }
        let q = newName.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return Array(all.prefix(10)) }
        return all.filter { $0.lowercased().hasPrefix(q) }.prefix(6).map { $0 }
    }

    /// Entering things late makes double entries easy; point out a recent one of the same pill.
    private var duplicateWarning: String? {
        let names = Set(draft.meds.map { $0.name.lowercased() })
        let mine = Set(draft.original.map(\.id))
        let near = store.entries(for: draft.profileID).first {
            !mine.contains($0.id) && names.contains($0.name.lowercased())
                && abs($0.takenAt.timeIntervalSince(draft.takenAt)) < 4 * 3600
        }
        guard let near else { return nil }
        return "Уже записано: \(near.label) в \(near.takenAt.formatted(date: .omitted, time: .shortened))"
    }
}

struct MedRow: View {
    @Binding var med: Med
    let doses: [String]
    @State private var typing = false
    @State private var typed = ""

    /// Known doses, the current one if it was typed by hand, and "no dose".
    private var options: [String] {
        var list = doses
        if !med.dose.isEmpty && !list.contains(med.dose) { list.insert(med.dose, at: 0) }
        return list + [""]
    }

    /// The dose as a tappable capsule: colored when set, a neutral "+ доза" when not.
    private var capsule: some View {
        HStack(spacing: 4) {
            if med.dose.isEmpty {
                Image(systemName: "plus").font(.caption.weight(.bold))
                Text("доза")
            } else {
                Text(med.dose)
                if !doses.isEmpty { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(med.dose.isEmpty ? Color.secondary.opacity(0.15) : PillColor.of(med.name).opacity(0.18), in: Capsule())
        .foregroundStyle(med.dose.isEmpty ? Color.secondary : PillColor.of(med.name))
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(PillColor.of(med.name)).frame(width: 10, height: 10)
            Text(med.name).font(.body.weight(.medium))
            Spacer(minLength: 12)
            if doses.isEmpty {
                Button { typed = med.dose; typing = true } label: { capsule }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dose:" + med.name)
            } else {
                Menu {
                    // A Picker lets the menu draw the checkmark itself, so all items line up.
                    Picker("Доза", selection: $med.dose) {
                        ForEach(options, id: \.self) { d in Text(d.isEmpty ? "Без дозы" : d).tag(d) }
                    }
                    .pickerStyle(.inline)
                    Section {
                        Button("Другая доза…") { typed = med.dose; typing = true }
                    }
                } label: { capsule }
                .accessibilityIdentifier("dose:" + med.name)
            }
        }
        .alert("Доза: \(med.name)", isPresented: $typing) {
            TextField("например 7.5 мг", text: $typed)
            Button("Готово") { med.dose = typed }
            Button("Отмена", role: .cancel) {}
        }
    }
}

/// Moves the time back from now in one tap.
struct TimeChips: View {
    @Binding var date: Date
    private let offsets: [(String, Double)] = [("Сейчас", 0), ("−15 мин", 15), ("−30 мин", 30), ("−1 ч", 60), ("−2 ч", 120), ("−3 ч", 180), ("−5 ч", 300), ("−8 ч", 480)]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(offsets, id: \.0) { title, minutes in
                    Button(title) { date = Date.now.addingTimeInterval(-minutes * 60) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}

struct Chips: View {
    let items: [String]
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { s in
                    Button(s) { onPick(s) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .tint(PillColor.of(s))
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}
