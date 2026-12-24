import AppKit
import InkwellCore
import UniformTypeIdentifiers

/// Writes your data wherever you want it.
@MainActor
enum Exporter {
    static func exportCSV(from log: StudyLog) {
        // The leading mark tells Excel the file is UTF-8, so accents survive.
        save("Study time", as: .commaSeparatedText) {
            Data(("\u{FEFF}" + CSVExport.text(sessions: log.sessions, subjectName: { log.name(of: $0) })).utf8)
        }
    }

    static func exportDiary(_ model: AppModel) {
        save("Diary", as: .plainText) {
            let days = DiaryPages.days(sessions: model.log.sessions, notes: model.diary.notes, calendar: model.statistics.calendar, today: model.statistics.today)
            return Data(DiaryExport.text(days: days, subjectName: { model.log.name(of: $0) }).utf8)
        }
    }

    static func exportSettings(_ settings: SettingsStore) {
        save("Inkwell settings", as: .json) { try Preferences.encoder.encode(settings.values) }
    }

    /// `done` gets something to tell you if it didn't work.
    static func importSettings(into settings: SettingsStore, done: @escaping (String?) -> Void) {
        let panel = NSOpenPanel()
        panel.message = "Choose settings you exported from Inkwell"
        panel.allowedContentTypes = [.json]
        show(panel) {
            guard let url = panel.url else { return }
            guard let data = try? Data(contentsOf: url), Preferences.isSettings(data) else { return done("That file doesn't hold Inkwell settings.") }
            settings.adopt(.reading(data))
            done(nil)
        }
    }

    private static func save(_ name: String, as type: UTType, _ contents: @escaping () throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(name) \(Date().formatted(.iso8601.year().month().day()))"
        panel.allowedContentTypes = [type]
        show(panel) {
            guard let url = panel.url else { return }
            do { try contents().write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
        }
    }

    private static func show(_ panel: NSSavePanel, then act: @escaping () -> Void) {
        let answer: (NSApplication.ModalResponse) -> Void = { if $0 == .OK { act() } }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: answer) } else { panel.begin(completionHandler: answer) }
    }
}
