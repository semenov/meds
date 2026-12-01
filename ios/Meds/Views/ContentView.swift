import SwiftUI

struct ContentView: View {
    @Environment(Store.self) private var store
    @AppStorage("profileID") private var selectedID = "me"
    @State private var editing: Draft?
    @State private var editingProfile: Profile?
    @State private var showSettings = false
    @State private var justSaved: [Entry] = []   // for the "Записано · Отменить" banner

    /// The selected profile, or the first one if it was deleted.
    private var pid: String {
        store.profiles.contains { $0.id == selectedID } ? selectedID : (store.profiles.first?.id ?? selectedID)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    QuickLog(profileID: pid, openEditor: { editing = $0 }, onSaved: { justSaved = $0 })
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                } header: {
                    Text("Записать")
                } footer: {
                    let hidden = store.hiddenCount(for: pid)
                    if hidden > 0 {
                        Button("Показать скрытые (\(hidden))") { store.unhidePresets(for: pid) }
                            .font(.footnote)
                    }
                }

                let last = store.lastTaken(for: pid)
                if !last.isEmpty {
                    Section("Последний приём") {
                        TimelineView(.periodic(from: .now, by: 60)) { ctx in
                            VStack(spacing: 10) {
                                ForEach(last) { e in LastTakenRow(entry: e, now: ctx.date) }
                            }
                        }
                    }
                }

                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.intakes) { i in
                            Button { editing = Draft(i) } label: { IntakeRow(intake: i, day: group.day) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) { store.delete(i) } label: { Label("Удалить", systemImage: "trash") }
                                }
                        }
                    } header: {
                        Text(dayTitle(group.day))
                    }
                }

                if store.entries(for: pid).isEmpty {
                    ContentUnavailableView("Пока пусто", systemImage: "pills",
                                           description: Text("Нажми «Добавить лекарство», чтобы записать первый приём. Потом лекарства появятся здесь — останется только отметить нужные."))
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top, spacing: 0) {
                ProfileBar(selectedID: pid, select: { selectedID = $0 }, edit: { editingProfile = $0 })
            }
            .safeAreaInset(edge: .bottom) {
                if !justSaved.isEmpty { SavedBanner(entries: $justSaved) }
            }
            .navigationTitle(store.profile(pid)?.name ?? "")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { SyncBadge() }
                        .accessibilityIdentifier("settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = Draft(profileID: pid)
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Новая запись")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.sync() }
            .sheet(item: $editing) { d in EntryEditor(draft: d) }
            .sheet(item: $editingProfile) { p in
                ProfileEditor(profile: p) { saved in selectedID = saved.id }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var days: [(day: Date, intakes: [Intake])] {
        let grouped = Dictionary(grouping: store.intakes(for: pid)) { store.dayKey($0.takenAt) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    private func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        let today = store.dayKey(.now)
        if d == today { return "Сегодня" }
        if d == cal.date(byAdding: .day, value: -1, to: today) { return "Вчера" }
        let t = d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU")))
        return t.prefix(1).uppercased() + t.dropFirst()   // "Воскресенье, 29 ноября"
    }
}

/// "Записано: … · Отменить" after a quick save; hides itself after a few seconds.
struct SavedBanner: View {
    @Environment(Store.self) private var store
    @Binding var entries: [Entry]

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 0) {
                Text("Записано").font(.subheadline.weight(.semibold))
                Text(entries.map(\.name).joined(separator: ", ") + " · " +
                     (entries.first?.takenAt.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) ?? ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button("Отменить") {
                store.delete(Intake(entries: entries))
                entries = []
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityIdentifier("banner:undo")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12).padding(.bottom, 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: entries.map(\.id)) {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation { entries = [] } }
        }
    }
}

struct IntakeRow: View {
    let intake: Intake
    let day: Date

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(intake.takenAt, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(.body, design: .rounded, weight: .semibold).monospacedDigit())
                if afterMidnight {
                    HStack(spacing: 3) {
                        Image(systemName: "moon.fill")
                        Text("ночь")
                    }
                    .font(.caption2)
                    .fixedSize()
                        .foregroundStyle(.indigo)
                }
            }
            .frame(width: 60, alignment: .leading)
            .frame(minHeight: 26, alignment: .center)
            VStack(alignment: .leading, spacing: 8) {
                // One line per med, the same for one med or a whole set.
                ForEach(intake.meds, id: \.self) { m in
                    HStack(spacing: 8) {
                        Circle().fill(PillColor.of(m.name)).frame(width: 8, height: 8)
                        Text(m.name).font(.body.weight(.medium))
                        Spacer(minLength: 8)
                        if !m.dose.isEmpty { MedTag(text: m.dose, color: PillColor.of(m.name)) }
                    }
                    .frame(minHeight: 26)
                }
                if !intake.note.isEmpty {
                    Text(intake.note).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    /// Given after midnight but counted toward the previous evening.
    private var afterMidnight: Bool {
        !Calendar.current.isDate(intake.takenAt, inSameDayAs: day)
    }
}

struct MedTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct LastTakenRow: View {
    let entry: Entry
    let now: Date

    var body: some View {
        HStack {
            Circle().fill(PillColor.of(entry.name)).frame(width: 10, height: 10)
            Text(entry.name).font(.subheadline.weight(.medium))
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(ago).font(.subheadline.weight(.semibold).monospacedDigit())
                Text(entry.takenAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "ru_RU"))))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var ago: String {
        let m = max(0, Int(now.timeIntervalSince(entry.takenAt) / 60))
        if m < 60 { return "\(m) мин назад" }
        let h = m / 60
        if h < 48 { return m % 60 == 0 ? "\(h) ч назад" : "\(h) ч \(m % 60) мин назад" }
        return "\(h / 24) дн назад"
    }
}

struct SyncBadge: View {
    @Environment(Store.self) private var store

    var body: some View {
        if store.syncing {
            ProgressView()
        } else if !store.configured || store.syncError != nil {
            Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange)
        } else if store.pendingCount > 0 {
            Image(systemName: "icloud.and.arrow.up").foregroundStyle(.secondary)
        } else {
            Image(systemName: "checkmark.icloud").foregroundStyle(.green)
        }
    }
}

/// One palette color: a bright card gradient with its own text color, and `ink` for text,
/// dots and tags on the screen background (per theme). Generated and checked against WCAG
/// (all text >= 4.5:1) by scripts/contrast.py, which prints the table below.
struct Swatch {
    let top: Color, bottom: Color
    /// Text on the card: white on the deeper colors, a deep shade of the hue on the light ones.
    let text: Color
    let ink: Color

    init(top: UInt32, bottom: UInt32, text: UInt32, ink: UInt32, inkDark: UInt32) {
        self.top = Color(UIColor(rgb: top))
        self.bottom = Color(UIColor(rgb: bottom))
        self.text = Color(UIColor(rgb: text))
        self.ink = Color(Self.adaptive(light: UIColor(rgb: ink), dark: UIColor(rgb: inkDark)))
    }

    /// Built outside the main actor: SwiftUI resolves colors on its render thread, and a
    /// main-actor closure there traps (the project's default isolation is MainActor).
    nonisolated private static func adaptive(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light }
    }

    var cardGradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

enum PillColor {
    static let swatches: [Swatch] = [
        Swatch(top: 0x5856D6, bottom: 0x4D4CBC, text: 0xFFFFFF, ink: 0x5856D6, inkDark: 0x7D7BDF),  // indigo
        Swatch(top: 0xFFA526, bottom: 0xFF9500, text: 0x452800, ink: 0xAB6400, inkDark: 0xFF9500),  // orange
        Swatch(top: 0x52CF72, bottom: 0x34C759, text: 0x0E3618, ink: 0x23853C, inkDark: 0x34C759),  // green
        Swatch(top: 0xDE274A, bottom: 0xC32241, text: 0xFFFFFF, ink: 0xDE274A, inkDark: 0xE5526E),  // pink
        Swatch(top: 0x4FBCCF, bottom: 0x30B0C7, text: 0x0B282E, ink: 0x237F8F, inkDark: 0x30B0C7),  // teal
        Swatch(top: 0xA44DD1, bottom: 0x9044B8, text: 0xFFFFFF, ink: 0xA44DD1, inkDark: 0xB166D7),  // purple
        Swatch(top: 0xFFD426, bottom: 0xFFCC00, text: 0x574500, ink: 0x8C7000, inkDark: 0xFFCC00),  // yellow
        Swatch(top: 0x0070EB, bottom: 0x0063CF, text: 0xFFFFFF, ink: 0x0070EB, inkDark: 0x2987EE),  // blue
        Swatch(top: 0xDB3329, bottom: 0xC12D24, text: 0xFFFFFF, ink: 0xDB3329, inkDark: 0xE15850),  // red
        Swatch(top: 0x26CFC8, bottom: 0x00C7BE, text: 0x003835, ink: 0x00837D, inkDark: 0x00C7BE),  // mint
    ]
    static var count: Int { swatches.count }

    /// Set by the store, see `assign(groups:)`.
    static var assigned: [String: Int] = [:]

    /// `groups`: each profile's medicines in order of first use. Colors are counted per
    /// profile, so the meds on one screen get the most distinct colors from the start of the
    /// palette (a name shared by two profiles keeps the color it got first).
    static func assign(groups: [[String]]) {
        var m: [String: Int] = [:]
        for names in groups {
            var rank = 0
            for n in names where m[n.lowercased()] == nil {
                m[n.lowercased()] = rank
                rank += 1
            }
        }
        assigned = m
    }

    /// Text, dots and tags for this medicine.
    static func of(_ name: String) -> Color { swatch(name).ink }


    static func swatch(_ name: String) -> Swatch {
        let key = name.lowercased()
        if let i = assigned[key] { return swatches[i % count] }
        // New medicine (just typed in the editor): the next color in line, so it doesn't
        // repeat one already on screen. The store reassigns colors once it is saved.
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return swatches[0] }
        let i = (assigned.values.max() ?? -1) + 1   // past every profile's colors
        assigned[key] = i
        return swatches[i % count]
    }
}
