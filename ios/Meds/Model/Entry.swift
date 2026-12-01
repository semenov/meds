import Foundation

/// Whoever takes the medicines: me, a child, a parent, a pet…
struct Profile: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var emoji: String = ""
    var color: Int = 0
    var position: Double = 0
    var deleted: Bool = false
    var updatedAt: Date = .now

    enum CodingKeys: String, CodingKey {
        case id, name, emoji, color, position, deleted
        case updatedAt = "updated_at"
    }

    init(name: String, emoji: String = "", color: Int = 0, position: Double = 0) {
        self.name = name
        self.emoji = emoji
        self.color = color
        self.position = position
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? ""
        color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        updatedAt = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .updatedAt))
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(emoji, forKey: .emoji)
        try c.encode(color, forKey: .color)
        try c.encode(position, forKey: .position)
        try c.encode(deleted, forKey: .deleted)
        try c.encode(updatedAt.timeIntervalSince1970, forKey: .updatedAt)
    }

    var avatar: String { emoji.isEmpty ? String(name.prefix(1)).uppercased() : emoji }
}

/// One medicine given to one profile at one moment. `takenAt` is when it was actually
/// taken (often entered later), `updatedAt` decides which edit wins when syncing.
struct Entry: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var profileID: String
    var name: String
    var dose: String
    var takenAt: Date
    var note: String = ""
    var deleted: Bool = false
    var updatedAt: Date = .now

    enum CodingKeys: String, CodingKey {
        case id, name, dose, note, deleted
        case profileID = "subject", takenAt = "taken_at", updatedAt = "updated_at"
    }

    init(profileID: String, name: String, dose: String, takenAt: Date) {
        self.profileID = profileID
        self.name = name
        self.dose = dose
        self.takenAt = takenAt
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        profileID = try c.decode(String.self, forKey: .profileID)
        name = try c.decode(String.self, forKey: .name)
        dose = try c.decodeIfPresent(String.self, forKey: .dose) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        takenAt = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .takenAt))
        updatedAt = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .updatedAt))
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(profileID, forKey: .profileID)
        try c.encode(name, forKey: .name)
        try c.encode(dose, forKey: .dose)
        try c.encode(note, forKey: .note)
        try c.encode(deleted, forKey: .deleted)
        try c.encode(takenAt.timeIntervalSince1970, forKey: .takenAt)
        try c.encode(updatedAt.timeIntervalSince1970, forKey: .updatedAt)
    }

    var label: String { dose.isEmpty ? name : "\(name) \(dose)" }
}

struct Med: Hashable {
    var name: String
    var dose: String
    var label: String { dose.isEmpty ? name : "\(name) \(dose)" }
}

/// Everything given to one profile at one moment: entries with the same `takenAt`.
struct Intake: Identifiable {
    var entries: [Entry]
    var id: String { entries[0].id }
    var profileID: String { entries[0].profileID }
    var takenAt: Date { entries[0].takenAt }
    var note: String { entries.first { !$0.note.isEmpty }?.note ?? "" }
    var meds: [Med] { entries.map { Med(name: $0.name, dose: $0.dose) } }
}

/// A medicine or a set of medicines given together regularly, shown as a one-tap button.
/// It is identified by the names only: the dose is whatever was given last, changed in the editor.
struct Preset: Hashable, Identifiable {
    var meds: [Med]
    var id: String { meds.map { $0.name.lowercased() }.sorted().joined(separator: "|") }
}

/// What the intake editor works on: a new intake, or an existing one (`original`).
struct Draft: Identifiable {
    let id = UUID()
    var original: [Entry] = []
    var profileID: String
    var takenAt: Date = .now
    var meds: [Med] = []
    var note: String = ""

    init(profileID: String, meds: [Med] = []) {
        self.profileID = profileID
        self.meds = meds
    }

    init(_ i: Intake) {
        original = i.entries
        profileID = i.profileID
        takenAt = i.takenAt
        meds = i.meds
        note = i.note
    }
}
