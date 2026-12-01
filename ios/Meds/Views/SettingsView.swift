import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editingProfile: Profile?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    HStack {
                        SyncBadge()
                        VStack(alignment: .leading) {
                            Text(status).font(.subheadline)
                            if let e = store.syncError { Text(e).font(.caption).foregroundStyle(.red) }
                        }
                    }
                    Button("Синхронизировать сейчас") { Task { await store.sync() } }
                        .disabled(store.syncing || !store.configured)
                } header: {
                    Text("Копия на сервере")
                } footer: {
                    Text("Все записи хранятся на телефоне (Файлы → На iPhone → Таблетки) и копируются на сервер, где каждый день сохраняется резервная копия.")
                }

                Section {
                    ForEach(store.profiles) { p in
                        Button { editingProfile = p } label: {
                            HStack {
                                Avatar(profile: p, size: 30)
                                Text(p.name).foregroundStyle(Color.primary)
                                Spacer()
                                Text("\(store.entries(for: p.id).count)").foregroundStyle(Color.secondary).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                        }
                    }
                    .onMove { store.moveProfiles(from: $0, to: $1) }
                    .onDelete { idx in
                        let list = store.profiles
                        for i in idx where list.count > 1 { store.delete(list[i]) }
                    }
                    Button("Добавить профиль", systemImage: "plus") { editingProfile = store.newProfile() }
                } header: {
                    HStack {
                        Text("Профили")
                        Spacer()
                        EditButton().font(.caption).textCase(nil)
                    }
                } footer: {
                    Text("Профиль — тот, кто принимает лекарства: вы, ребёнок, родители, питомец.")
                }

                Section("Сутки") {
                    Stepper("Новый день начинается в \(store.dayStartHour):00", value: $store.dayStartHour, in: 0...12)
                    Text("Таблетки, выпитые после полуночи, но до этого времени, считаются за предыдущий вечер.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Экспорт") {
                    ShareLink(item: store.exportText()) {
                        Label("Поделиться списком текстом", systemImage: "square.and.arrow.up")
                    }
                    LabeledContent("Записей", value: "\(store.live.count)")
                }

                Section("Сервер") {
                    TextField("https://…", text: $store.serverURL)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    SecureField("Токен", text: $store.token)
                    Button("Загрузить всё заново") { Task { await store.resync() } }
                        .disabled(store.syncing || !store.configured)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .sheet(item: $editingProfile) { p in ProfileEditor(profile: p) }
        }
    }

    private var status: String {
        if !store.configured { return "Сервер не настроен" }
        if store.syncing { return "Синхронизация…" }
        var s = store.lastSync.map { "Синхронизировано \($0.formatted(.relative(presentation: .named).locale(Locale(identifier: "ru_RU"))))" } ?? "Ещё не синхронизировано"
        if store.pendingCount > 0 { s += " · не отправлено: \(store.pendingCount)" }
        return s
    }
}
