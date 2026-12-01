import SwiftUI

extension Profile {
    var swatch: Swatch { PillColor.swatches[color % PillColor.count] }
    /// Text and outlines in this profile's color.
    var tint: Color { swatch.ink }
}

struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 28

    var body: some View {
        Text(profile.avatar)
            .font(.system(size: size * (profile.emoji.isEmpty ? 0.5 : 0.62), weight: .bold, design: .rounded))
            .foregroundStyle(profile.swatch.text)
            .frame(width: size, height: size)
            .background(profile.swatch.cardGradient, in: Circle())
    }
}

/// Who the screen is about. Tap to switch, long-press to edit, "+" to add someone.
struct ProfileBar: View {
    @Environment(Store.self) private var store
    let selectedID: String
    let select: (String) -> Void
    let edit: (Profile) -> Void
    @State private var deleting: Profile?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.profiles) { p in
                    let on = p.id == selectedID
                    Button { select(p.id) } label: {
                        HStack(spacing: 6) {
                            Avatar(profile: p, size: 26)
                            Text(p.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                        .background(on ? p.tint.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                        .overlay(Capsule().stroke(on ? p.tint : .clear, lineWidth: 1.5))
                        .foregroundStyle(on ? p.tint : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile:" + p.name)
                    .contextMenu {
                        Button("Изменить", systemImage: "pencil") { edit(p) }
                        Button("Удалить", systemImage: "trash", role: .destructive) { deleting = p }
                    }
                }
                Button { edit(store.newProfile()) } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(Color.secondary.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Добавить профиль")
                .accessibilityIdentifier("profile:add")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
        .confirmationDialog("Удалить профиль «\(deleting?.name ?? "")»?", isPresented: .constant(deleting != nil), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let p = deleting { store.delete(p) }
                deleting = nil
            }
            Button("Отмена", role: .cancel) { deleting = nil }
        } message: {
            Text("Профиль пропадёт из приложения. Его записи останутся в резервной копии на сервере.")
        }
    }
}

struct ProfileEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    var onSave: (Profile) -> Void = { _ in }
    @FocusState private var nameFocused: Bool

    private static let emojis = ["🙂", "👶", "👧", "👦", "👩", "👨", "👵", "👴", "🐶", "🐱", "🐰", "🐹", "🐦", "🐴", "❤️", "⭐️"]

    private var isNew: Bool { store.profile(profile.id) == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        Avatar(profile: profile.name.isEmpty && profile.emoji.isEmpty ? Profile(name: "?", color: profile.color) : profile, size: 84)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Кто это") {
                    TextField("Имя: Я, Маша, Мама, Песик…", text: $profile.name)
                        .focused($nameFocused)
                }
                Section("Значок") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(Self.emojis, id: \.self) { e in
                            Button { profile.emoji = profile.emoji == e ? "" : e } label: {
                                Text(e).font(.title2)
                                    .frame(width: 38, height: 38)
                                    .background(profile.emoji == e ? profile.tint.opacity(0.25) : .clear, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("или свой эмодзи", text: Binding(
                        get: { Self.emojis.contains(profile.emoji) ? "" : profile.emoji },
                        set: { profile.emoji = String($0.suffix(1)) }))
                }
                Section("Цвет") {
                    HStack {
                        ForEach(PillColor.swatches.indices, id: \.self) { i in
                            Button { profile.color = i } label: {
                                Circle().fill(PillColor.swatches[i].cardGradient)
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(.primary, lineWidth: profile.color == i ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Новый профиль" : "Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Добавить" : "Сохранить") {
                        store.save(profile)
                        onSave(profile)
                        dismiss()
                    }
                    .bold()
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if isNew { nameFocused = true } }
        }
    }
}
