import Foundation
import Observation

/// All profiles and entries, kept in Documents/meds.json (visible in Files → On My iPhone → Таблетки) and
/// synced with the meds server. Local edits are recorded in `pending` until the server has them.
@Observable
final class Store {
    private(set) var entries: [Entry] = []
    private(set) var allProfiles: [Profile] = []
    private(set) var syncing = false
    private(set) var lastSync: Date?
    private(set) var syncError: String?

    private var pending: [String: Int64] = [:]          // entry id → updatedAt (ms) not yet on the server
    private var pendingProfiles: [String: Int64] = [:]  // the same for profiles
    private var cursor: Int64 = 0

    var serverURL: String {
        didSet { defaults.set(serverURL, forKey: "serverURL") }
    }
    var token: String {
        didSet { defaults.set(token, forKey: "token") }
    }
    /// Entries before this hour count toward the previous day (pills taken after midnight).
    var dayStartHour: Int {
        didSet { defaults.set(dayStartHour, forKey: "dayStartHour") }
    }

    var pendingCount: Int { pending.count + pendingProfiles.count }

    /// Preset buttons the user hid, as "profileID|presetID".
    private(set) var hiddenPresets: Set<String> {
        didSet { defaults.set(Array(hiddenPresets), forKey: "hiddenPresets") }
    }

    /// meds.json. Version 1: all times are integers (see `Stamp`). No version: float seconds.
    private struct Saved: Codable {
        var version: Int? = 1
        var entries: [Entry]
        var profiles: [Profile]?
        var pending: [String: Int64]
        var pendingProfiles: [String: Int64]?
        var cursor: Int64
        var lastSync: Int64?   // unix ms
    }

    private struct SavedV0: Decodable {
        var entries: [Entry]
        var profiles: [Profile]?
        var pending: [String: Double]
        var pendingProfiles: [String: Double]?
        var cursor: Int64
        var lastSync: Double?
    }

    /// UI tests launch the app with `-uitest`: separate files and settings, demo data, no server.
    static let uiTest = ProcessInfo.processInfo.arguments.contains("-uitest")

    private let defaults: UserDefaults
    private let file: URL
    private let textFile: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if Self.uiTest {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uitest")
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            file = dir.appendingPathComponent("meds.json")
            textFile = dir.appendingPathComponent("meds.txt")
            UserDefaults.standard.removePersistentDomain(forName: "meds-uitest")
            defaults = UserDefaults(suiteName: "meds-uitest")!
        } else {
            file = docs.appendingPathComponent("meds.json")
            textFile = docs.appendingPathComponent("Таблетки.txt")
            defaults = .standard
        }
        let d = defaults
        var url = d.string(forKey: "serverURL") ?? ""
        var tok = d.string(forKey: "token") ?? ""
        if !Self.uiTest, url.isEmpty || tok.isEmpty,
           let f = Bundle.main.url(forResource: "ServerDefaults", withExtension: "json"),
           let data = try? Data(contentsOf: f),
           let def = try? JSONDecoder().decode([String: String].self, from: data) {
            if url.isEmpty { url = def["url"] ?? "" }
            if tok.isEmpty { tok = def["token"] ?? "" }
        }
        serverURL = url
        token = tok
        dayStartHour = d.object(forKey: "dayStartHour") as? Int ?? 5
        hiddenPresets = Set(d.stringArray(forKey: "hiddenPresets") ?? [])
        if Self.uiTest { seedDemo() } else { load() }
        if profiles.isEmpty {
            // First launch: one profile to start with. The old timestamp lets any version
            // already on the server win.
            var me = Profile(name: "Я", emoji: "🙂")
            me.id = "me"
            me.updatedAt = 1000   // 1 s after the epoch: any real edit wins over it
            allProfiles.append(me)
            pendingProfiles[me.id] = me.updatedAt
            persist()
        }
    }

    /// Demo data for UI tests: a person with a day and a night pill, a pet with two sets.
    private func seedDemo() {
        var me = Profile(name: "Я", emoji: "🙂", color: 0, position: 0)
        me.id = "me"
        var dog = Profile(name: "Песик", emoji: "🐶", color: 1, position: 1)
        dog.id = "dog"
        allProfiles = [me, dog]
        let today = Calendar.current.startOfDay(for: .now)
        for day in 1...5 {
            let d = today.addingTimeInterval(Double(-day) * 86400)
            entries.append(Entry(profileID: "me", name: "Магний", dose: "200 мг", takenAt: d.addingTimeInterval(14 * 3600)))
            entries.append(Entry(profileID: "me", name: "Мелатонин", dose: day % 2 == 0 ? "1.5 мг" : "3 мг",
                                 takenAt: d.addingTimeInterval(26 * 3600)))
            for n in ["Пробиотик", "Омега-3"] {
                entries.append(Entry(profileID: "dog", name: n, dose: "", takenAt: d.addingTimeInterval(15 * 3600)))
            }
            for n in ["Пробиотик", "Омега-3", "Глюкозамин", "Хондроитин"] {
                entries.append(Entry(profileID: "dog", name: n, dose: "", takenAt: d.addingTimeInterval(25.5 * 3600)))
            }
        }
        recolor()
    }

    // MARK: Profiles

    var profiles: [Profile] {
        allProfiles.filter { !$0.deleted }.sorted { ($0.position, $0.name) < ($1.position, $1.name) }
    }

    func profile(_ id: String) -> Profile? { allProfiles.first { $0.id == id } }

    func newProfile() -> Profile {
        let used = Set(profiles.map(\.color))
        let color = (0..<PillColor.count).first { !used.contains($0) } ?? profiles.count
        return Profile(name: "", color: color, position: (profiles.map(\.position).max() ?? -1) + 1)
    }

    func save(_ p: Profile) {
        var p = p
        p.name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.name.isEmpty else { return }
        p.updatedAt = Stamp.now
        if let i = allProfiles.firstIndex(where: { $0.id == p.id }) { allProfiles[i] = p } else { allProfiles.append(p) }
        pendingProfiles[p.id] = p.updatedAt
        persist()
        Task { await sync() }
    }

    /// Hides the profile; its entries stay in the backup.
    func delete(_ p: Profile) {
        var p = p
        p.deleted = true
        save(p)
    }

    func moveProfiles(from: IndexSet, to: Int) {
        var list = profiles
        list.move(fromOffsets: from, toOffset: to)
        for (i, var p) in list.enumerated() where p.position != Double(i) {
            p.position = Double(i)
            save(p)
        }
    }

    // MARK: Queries

    var live: [Entry] { entries.filter { !$0.deleted } }

    func entries(for s: String) -> [Entry] {
        live.filter { $0.profileID == s }.sorted { $0.takenAt > $1.takenAt }
    }

    /// Intakes, newest first. Entries keep their insertion order inside an intake.
    func intakes(for s: String) -> [Intake] {
        let mine = live.filter { $0.profileID == s }
        let grouped = Dictionary(grouping: mine) { $0.takenAt }
        return grouped.keys.sorted(by: >).map { Intake(entries: grouped[$0]!) }
    }

    /// A set of meds given together regularly, named after the time it is usually given.
    struct MedSet: Identifiable {
        var preset: Preset
        var title: String    // "Ночь"
        var symbol: String   // SF Symbol
        var id: String { preset.id }
    }

    /// The meds of this profile for the quick-log chips: everything given in the last 30
    /// days, most frequent first, each with the dose it was given last.
    func regularMeds(for s: String) -> [Med] {
        let since = Date.now.addingTimeInterval(-30 * 86400)
        var count: [String: Int] = [:], name: [String: String] = [:]
        for e in entries(for: s) where e.takenAt > since {
            let k = e.name.lowercased()
            if hiddenPresets.contains(s + "|" + k) { continue }
            count[k, default: 0] += 1
            if name[k] == nil { name[k] = e.name }   // newest spelling
        }
        return count.keys
            .sorted { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : name[$0]! < name[$1]! }
            .map { Med(name: name[$0]!, dose: lastDose(for: s, name: name[$0]!)) }
    }

    /// Sets (2+ meds) given together at least twice in the last 2 weeks, so a changed regimen
    /// replaces the old ones on its own. Ordered by the time of day they are usually given.
    func medSets(for s: String) -> [MedSet] {
        let since = Date.now.addingTimeInterval(-14 * 86400)
        var groups: [String: (preset: Preset, hours: [Double])] = [:]
        for i in intakes(for: s) where i.takenAt > since && i.entries.count > 1 {
            let p = Preset(meds: i.meds)
            if hiddenPresets.contains(s + "|" + p.id) { continue }
            let c = Calendar.current.dateComponents([.hour, .minute], from: i.takenAt)
            // Hours counted from the start of the day (05:00), so 01:30 sorts after 23:00.
            let h = (Double(c.hour! - dayStartHour + 24).truncatingRemainder(dividingBy: 24)) + Double(c.minute!) / 60
            groups[p.id, default: (p, [])].hours.append(h)
        }
        return groups.values
            .filter { $0.hours.count >= 2 }
            .map { g -> (MedSet, Double) in
                let mid = g.hours.sorted()[g.hours.count / 2]
                let clock = (mid + Double(dayStartHour)).truncatingRemainder(dividingBy: 24)
                let (title, symbol): (String, String) = switch clock {
                case 5..<12: ("Утро", "sunrise.fill")
                case 12..<18: ("День", "sun.max.fill")
                case 18..<23: ("Вечер", "sunset.fill")
                default: ("Ночь", "moon.fill")
                }
                var p = g.preset
                p.meds = p.meds.map { Med(name: $0.name, dose: lastDose(for: s, name: $0.name)) }
                return (MedSet(preset: p, title: title, symbol: symbol), mid)
            }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    func hide(_ p: Preset, for s: String) { hiddenPresets.insert(s + "|" + p.id) }

    func unhidePresets(for s: String) { hiddenPresets = hiddenPresets.filter { !$0.hasPrefix(s + "|") } }

    func hiddenCount(for s: String) -> Int { hiddenPresets.filter { $0.hasPrefix(s + "|") }.count }

    /// Last intake of every medicine used in the last 30 days.
    func lastTaken(for s: String) -> [Entry] {
        let since = Date.now.addingTimeInterval(-30 * 86400)
        var byName: [String: Entry] = [:]
        for e in live where e.profileID == s && e.takenAt > since {
            let k = e.name.lowercased()
            if byName[k].map({ e.takenAt > $0.takenAt }) ?? true { byName[k] = e }
        }
        return byName.values.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    func knownNames(for s: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for e in entries(for: s) where seen.insert(e.name.lowercased()).inserted { out.append(e.name) }
        return out
    }

    func knownDoses(for s: String, name: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for e in entries(for: s) where e.name.lowercased() == name.lowercased() && !e.dose.isEmpty {
            if seen.insert(e.dose).inserted { out.append(e.dose) }
        }
        return out
    }

    /// The "day" an entry belongs to: 01:30 on the 2nd still counts as the evening of the 1st.
    func dayKey(_ d: Date) -> Date {
        Calendar.current.startOfDay(for: d.addingTimeInterval(-Double(dayStartHour) * 3600))
    }

    // MARK: Edits

    /// Saves an intake: entries matching a med by name keep their id, removed meds are deleted.
    @discardableResult
    func save(_ d: Draft) -> [Entry] {
        var remaining = d.original
        var saved: [Entry] = []
        let note = d.note.trimmingCharacters(in: .whitespacesAndNewlines)
        for m in d.meds {
            let name = Self.medName(m.name)
            guard !name.isEmpty else { continue }
            var e: Entry
            if let i = remaining.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                e = remaining.remove(at: i)
            } else {
                e = Entry(profileID: d.profileID, name: name, dose: "", takenAt: d.takenAt)
            }
            e.profileID = d.profileID
            e.name = name
            e.dose = Self.normalizeDose(m.dose)
            e.takenAt = d.takenAt
            e.note = note
            upsert(e)
            saved.append(e)
        }
        for var e in remaining {
            e.deleted = true
            upsert(e)
        }
        persist()
        Task { await sync() }
        return saved.map { e in entries.first { $0.id == e.id } ?? e }
    }

    func delete(_ i: Intake) {
        for var e in i.entries {
            e.deleted = true
            upsert(e)
        }
        persist()
        Task { await sync() }
    }

    private func upsert(_ e: Entry) {
        var e = e
        e.updatedAt = Stamp.now
        if let i = entries.firstIndex(where: { $0.id == e.id }) { entries[i] = e } else { entries.append(e) }
        pending[e.id] = e.updatedAt
    }

    /// The dose used most recently with this medicine.
    func lastDose(for s: String, name: String) -> String {
        entries(for: s).first { $0.name.lowercased() == name.lowercased() }?.dose ?? ""
    }

    /// "мелатонин" → "Мелатонин": first letter capitalized, the rest as typed.
    static func medName(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func normalizeDose(_ s: String) -> String {
        // "7,5мг" → "7.5 мг"
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: #"^([\d./]+)\s*([^\d\s./].*)$"#, with: "$1 $2", options: .regularExpression)
    }

    // MARK: Sync

    var configured: Bool { !serverURL.isEmpty && !token.isEmpty }

    func sync() async {
        guard configured, !syncing, let base = URL(string: serverURL) else { return }
        syncing = true
        defer { syncing = false }
        let url = base.appendingPathComponent("api/sync")
        do {
            let batch = entries.filter { pending[$0.id] != nil }
            let pbatch = allProfiles.filter { pendingProfiles[$0.id] != nil }
            if !batch.isEmpty || !pbatch.isEmpty {
                struct Push: Encodable { var entries: [Entry]; var profiles: [Profile] }
                var req = request(url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONEncoder().encode(Push(entries: batch, profiles: pbatch))
                _ = try await send(req)
                for e in batch where pending[e.id] == e.updatedAt { pending[e.id] = nil }
                for p in pbatch where pendingProfiles[p.id] == p.updatedAt { pendingProfiles[p.id] = nil }
            }
            var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            comps.queryItems = [URLQueryItem(name: "since", value: String(cursor))]
            struct Page: Decodable { var entries: [Entry]; var profiles: [Profile]; var cursor: Int64 }
            let page = try JSONDecoder().decode(Page.self, from: try await send(request(comps.url!)))
            for r in page.profiles {
                if let i = allProfiles.firstIndex(where: { $0.id == r.id }) {
                    if allProfiles[i].updatedAt <= r.updatedAt, pendingProfiles[r.id] == nil { allProfiles[i] = r }
                } else {
                    allProfiles.append(r)
                }
            }
            for r in page.entries {
                if let i = entries.firstIndex(where: { $0.id == r.id }) {
                    if entries[i].updatedAt <= r.updatedAt, pending[r.id] == nil { entries[i] = r }
                } else {
                    entries.append(r)
                }
            }
            cursor = page.cursor
            lastSync = .now
            syncError = nil
        } catch {
            syncError = error.localizedDescription
        }
        persist()
    }

    /// Forget the sync position and download everything again (after changing the server).
    func resync() async {
        cursor = 0
        for e in entries { pending[e.id] = e.updatedAt }
        for p in allProfiles { pendingProfiles[p.id] = p.updatedAt }
        await sync()
    }

    private func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    private func send(_ r: URLRequest) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw NSError(domain: "meds", code: code, userInfo: [NSLocalizedDescriptionKey:
                code == 401 ? "Неверный токен" : "Сервер ответил \(code): \(String(decoding: data.prefix(200), as: UTF8.self))"])
        }
        return data
    }

    // MARK: Files

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        struct Version: Decodable { var version: Int? }
        let s: Saved
        if (try? JSONDecoder().decode(Version.self, from: data))?.version != nil {
            guard let v1 = try? JSONDecoder().decode(Saved.self, from: data) else { return }
            s = v1
        } else {
            let dec = JSONDecoder()
            dec.userInfo[Stamp.legacy] = true
            guard let v0 = try? dec.decode(SavedV0.self, from: data) else { return }
            // The same conversion as for the records, so pending stamps still match them.
            s = Saved(entries: v0.entries, profiles: v0.profiles,
                      pending: v0.pending.mapValues(Stamp.ms),
                      pendingProfiles: v0.pendingProfiles?.mapValues(Stamp.ms),
                      cursor: v0.cursor, lastSync: v0.lastSync.map(Stamp.ms))
        }
        entries = s.entries
        allProfiles = s.profiles ?? []
        pending = s.pending
        pendingProfiles = s.pendingProfiles ?? [:]
        cursor = s.cursor
        lastSync = s.lastSync.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
        recolor()
    }

    private func recolor() {
        let ordered = live.sorted { $0.takenAt < $1.takenAt }
        PillColor.assign(groups: profiles.map { p in ordered.filter { $0.profileID == p.id }.map(\.name) })
    }

    private func persist() {
        recolor()
        let s = Saved(entries: entries, profiles: allProfiles,
                      pending: pending, pendingProfiles: pendingProfiles,
                      cursor: cursor, lastSync: lastSync.map { Stamp.ms($0.timeIntervalSince1970) })
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: file, options: .atomic) }
        try? exportText().write(to: textFile, atomically: true, encoding: .utf8)
    }

    /// The whole log as text, in the same format as the old notes (one line per intake).
    func exportText() -> String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy HH:mm"
        return profiles.map { p in
            let title = "\(p.emoji) \(p.name)".trimmingCharacters(in: .whitespaces)
            let lines = intakes(for: p.id).reversed().map { i in
                "\(f.string(from: i.takenAt)) " + i.meds.map(\.label).joined(separator: " ") + (i.note.isEmpty ? "" : " — \(i.note)")
            }
            return ([title] + lines).joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}
