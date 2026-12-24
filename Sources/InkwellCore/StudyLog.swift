import Combine
import Foundation

/// Every session you've studied, kept in one readable JSON file.
@MainActor
public final class StudyLog: ObservableObject {
    @Published public private(set) var subjects: [Subject] = []
    /// Oldest first.
    @Published public private(set) var sessions: [StudySession] = []
    /// Something you should know about the file, in plain words.
    @Published public private(set) var problem: String?

    public let fileURL: URL
    private let unfinishedURL: URL
    private let fileManager = FileManager.default

    private struct Contents: Codable {
        var version = 1
        var subjects: [Subject]
        var sessions: [StudySession]
    }

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("study-log.json")
        unfinishedURL = directory.appendingPathComponent("unfinished-session.json")
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            problem = "Inkwell can't create its folder at \(directory.path), so study time won't be kept."
        }
        load()
        recoverUnfinishedSession()
    }

    // MARK: Subjects

    public var activeSubjects: [Subject] { subjects.filter { !$0.isArchived } }

    public func subject(_ id: UUID) -> Subject? { subjects.first { $0.id == id } }

    public func name(of id: UUID) -> String { subject(id)?.name ?? "Removed subject" }

    /// Adds a subject, or brings back the one that already has this name.
    @discardableResult
    public func addSubject(named name: String) -> Subject? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let index = subjects.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            if subjects[index].isArchived {
                subjects[index].isArchived = false
                save()
            }
            return subjects[index]
        }
        let subject = Subject(name: name)
        subjects.append(subject)
        save()
        return subject
    }

    public func renameSubject(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = subjects.firstIndex(where: { $0.id == id }), subjects[index].name != name else { return }
        subjects[index].name = name
        save()
    }

    /// Takes a subject out of the pickers. Time already logged under it stays.
    /// The last one can't be removed, so there is always something to study.
    public func removeSubject(_ id: UUID) {
        guard activeSubjects.count > 1, let index = subjects.firstIndex(where: { $0.id == id }) else { return }
        if sessions.contains(where: { $0.subjectID == id }) {
            subjects[index].isArchived = true
        } else {
            subjects.remove(at: index)
        }
        save()
    }

    // MARK: Sessions

    public func add(_ session: StudySession) {
        sessions.removeAll { $0.id == session.id }
        let index = sessions.firstIndex { $0.start > session.start } ?? sessions.endIndex
        sessions.insert(session, at: index)
        save()
    }

    public func update(_ session: StudySession) {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        add(session)
    }

    public func session(_ id: UUID) -> StudySession? { sessions.last { $0.id == id } }

    public func setOutcome(_ outcome: Outcome?, of id: UUID) {
        guard var session = session(id), session.outcome != outcome else { return }
        session.outcome = outcome
        update(session)
    }

    /// Changes what these sessions say you were working on.
    public func setAim(_ aim: String?, of ids: Set<UUID>) {
        let aim = aim?.trimmingCharacters(in: .whitespacesAndNewlines)
        var hasChanged = false
        for index in sessions.indices where ids.contains(sessions[index].id) && sessions[index].aim != aim {
            sessions[index].aim = aim?.isEmpty == true ? nil : aim
            hasChanged = true
        }
        if hasChanged { save() }
    }

    /// Things you said you'd do and haven't finished, newest first: each phrase counts by how
    /// it last went.
    public func openAims(since: Date, limit: Int) -> [StudySession] {
        var seen: Set<String> = [], open: [StudySession] = []
        for session in sessions.reversed() {
            guard session.start >= since, open.count < limit else { break }
            guard let aim = session.aim, seen.insert(aim.lowercased()).inserted else { continue }
            if session.outcome == .partly || session.outcome == .notYet { open.append(session) }
        }
        return open
    }

    /// The last things you said you were working on, newest first.
    public func recentAims(_ limit: Int) -> [String] {
        var seen: Set<String> = [], aims: [String] = []
        for session in sessions.reversed() {
            guard aims.count < limit else { break }
            if let aim = session.aim, seen.insert(aim.lowercased()).inserted { aims.append(aim) }
        }
        return aims
    }

    public func deleteSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        save()
    }

    // MARK: Files

    /// Keeps a copy of the block being timed, or clears it with nil.
    public func saveUnfinished(_ session: StudySession?) {
        guard let session else {
            try? fileManager.removeItem(at: unfinishedURL)
            return
        }
        try? Self.encoder.encode(session).write(to: unfinishedURL, options: .atomic)
    }

    private func recoverUnfinishedSession() {
        guard let data = try? Data(contentsOf: unfinishedURL) else { return }
        if let session = try? Self.decoder.decode(StudySession.self, from: data),
           !sessions.contains(where: { $0.id == session.id }) {
            add(session)
        }
        saveUnfinished(nil)
    }

    private func load() {
        defer {
            if activeSubjects.isEmpty { subjects.append(Subject(name: "General")) }
        }
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        do {
            let contents = try Self.decoder.decode(Contents.self, from: Data(contentsOf: fileURL))
            subjects = contents.subjects
            sessions = contents.sessions.filter { !$0.segments.isEmpty }.sorted { $0.start < $1.start }
        } catch {
            // Never write over a log that can't be read: set it aside so it can be repaired.
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("study-log-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            do {
                try fileManager.moveItem(at: fileURL, to: aside)
                problem = "Your study log couldn't be read, so Inkwell started a new one. The old file is kept as \(aside.lastPathComponent)."
            } catch {
                problem = "Your study log couldn't be read or set aside. Check the file at \(fileURL.path)."
                canSave = false
            }
        }
    }

    private var canSave = true

    private func save() {
        guard canSave else { return }
        do {
            let data = try Self.encoder.encode(Contents(subjects: subjects, sessions: sessions))
            try data.write(to: fileURL, options: .atomic)
            if saveFailed {
                saveFailed = false
                problem = nil
            }
        } catch {
            saveFailed = true
            problem = "Your latest study time couldn't be saved: \(error.localizedDescription)"
        }
    }

    private var saveFailed = false

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
