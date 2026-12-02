import Foundation

/// Times on disk and on the wire are integers, never floats: a float time that goes through
/// JSON and back can come out a hair different, and then equal times stop comparing equal.
/// When a med was taken is whole unix seconds; when a record was last edited is unix
/// milliseconds, so two quick edits still get different stamps.
enum Stamp {
    static var now: Int64 { ms(Date.now.timeIntervalSince1970) }
    static func seconds(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970.rounded()) }
    static func ms(_ seconds: Double) -> Int64 { Int64((seconds * 1000).rounded()) }
    /// Set in a decoder's userInfo to read a file written when times were float seconds.
    static let legacy = CodingUserInfoKey(rawValue: "legacyFloatTimes")!
}

extension Decoder {
    var legacyTimes: Bool { userInfo[Stamp.legacy] as? Bool == true }
}

extension KeyedDecodingContainer {
    func decodeSeconds(_ k: Key, legacy: Bool) throws -> Int64 {
        legacy ? Int64(try decode(Double.self, forKey: k).rounded()) : try decode(Int64.self, forKey: k)
    }
    func decodeMs(_ k: Key, legacy: Bool) throws -> Int64 {
        legacy ? Stamp.ms(try decode(Double.self, forKey: k)) : try decode(Int64.self, forKey: k)
    }
}

/// Whoever takes the medicines: me, a child, a parent, a pet…
struct Profile: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var emoji: String = ""
    var color: Int = 0
    var position: Double = 0
    var deleted: Bool = false
    var updatedAt: Int64 = Stamp.now   // unix ms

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
        updatedAt = try c.decodeMs(.updatedAt, legacy: d.legacyTimes)
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(emoji, forKey: .emoji)
        try c.encode(color, forKey: .color)
        try c.encode(position, forKey: .position)
        try c.encode(deleted, forKey: .deleted)
        try c.encode(updatedAt, forKey: .updatedAt)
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
    private var takenSeconds: Int64   // unix seconds
    var note: String = ""
    var deleted: Bool = false
    var updatedAt: Int64 = Stamp.now   // unix ms

    /// Always whole seconds, so entries of one intake have exactly the same time.
    var takenAt: Date {
        get { Date(timeIntervalSince1970: TimeInterval(takenSeconds)) }
        set { takenSeconds = Stamp.seconds(newValue) }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, dose, note, deleted
        case profileID = "subject", takenAt = "taken_at", updatedAt = "updated_at"
    }

    init(profileID: String, name: String, dose: String, takenAt: Date) {
        self.profileID = profileID
        self.name = name
        self.dose = dose
        self.takenSeconds = Stamp.seconds(takenAt)
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        profileID = try c.decode(String.self, forKey: .profileID)
        name = try c.decode(String.self, forKey: .name)
        dose = try c.decodeIfPresent(String.self, forKey: .dose) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        takenSeconds = try c.decodeSeconds(.takenAt, legacy: d.legacyTimes)
        updatedAt = try c.decodeMs(.updatedAt, legacy: d.legacyTimes)
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(profileID, forKey: .profileID)
        try c.encode(name, forKey: .name)
        try c.encode(dose, forKey: .dose)
        try c.encode(note, forKey: .note)
        try c.encode(deleted, forKey: .deleted)
        try c.encode(takenSeconds, forKey: .takenAt)
        try c.encode(updatedAt, forKey: .updatedAt)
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
