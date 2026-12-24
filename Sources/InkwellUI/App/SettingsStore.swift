import Foundation
import Observation
import SwiftUI

/// Holds the settings and writes them to `settings.json` next to the study log.
///
/// Read a setting by its name, as in `settings.miniSize`, and a view follows that one alone.
/// There are over a hundred of them, and redrawing everything for each step of a slider is
/// what used to make Settings slow.
@MainActor
@dynamicMemberLookup
public final class SettingsStore: Observable {
    private var stored: Preferences
    private let everything = Signal()
    private var signals: [PartialKeyPath<Preferences>: (signal: Signal, isSame: (Preferences, Preferences) -> Bool)] = [:]
    private var listeners: [(_ old: Preferences, _ new: Preferences) -> Void] = []

    private let fileURL: URL
    private var pendingSave: Task<Void, Never>?

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("settings.json")
        stored = (try? Data(contentsOf: fileURL)).map(Preferences.reading) ?? Preferences()
    }

    public subscript<Value: Equatable>(dynamicMember path: WritableKeyPath<Preferences, Value>) -> Value {
        get {
            if signals[path] == nil {
                signals[path] = (Signal(), { $0[keyPath: path] == $1[keyPath: path] })
            }
            signals[path]?.signal.follow()
            return stored[keyPath: path]
        }
        set {
            var next = stored
            next[keyPath: path] = newValue
            change(to: next)
        }
    }

    /// All of them at once. A view that reads this is redrawn by every change there is.
    public var values: Preferences {
        get {
            everything.follow()
            return stored
        }
        set { change(to: newValue) }
    }

    func binding<Value: Equatable>(_ path: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        _ = self[dynamicMember: path] // The view asking for it should follow it.
        return Binding(get: { self[dynamicMember: path] }, set: { self[dynamicMember: path] = $0 })
    }

    /// Changes several at once, as a single step.
    func change(_ edit: (inout Preferences) -> Void) {
        var next = stored
        edit(&next)
        change(to: next)
    }

    /// Everything as it was at the start, apart from what you've made yourself.
    func startOver() { adopt(Preferences(), keepingLooks: true) }

    /// Takes over the settings from somewhere else. What you're working on stays yours.
    func adopt(_ preferences: Preferences, keepingLooks: Bool = false) {
        change { mine in
            var new = preferences
            (new.aim, new.subjectID, new.subjectInks) = (mine.aim, mine.subjectID, mine.subjectInks)
            if keepingLooks { new.savedLooks = mine.savedLooks }
            mine = new
        }
    }

    /// For the parts of the app that aren't views.
    func onChange(_ listener: @escaping (_ old: Preferences, _ new: Preferences) -> Void) { listeners.append(listener) }

    private func change(to new: Preferences) {
        let old = stored
        guard new != old else { return }
        let changed = signals.values.filter { !$0.isSame(old, new) }.map(\.signal) + [everything]
        changed.forEach { $0.willChange() }
        stored = new
        changed.forEach { $0.didChange() }
        listeners.forEach { $0(old, new) }
        saveSoon()
    }

    /// Dragging a slider changes a value many times a second, so wait for it to settle.
    private func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        try? Preferences.encoder.encode(stored).write(to: fileURL, options: .atomic)
    }
}

/// Something a view can follow without there being a value behind it.
private final class Signal: Observable {
    private let registrar = ObservationRegistrar()
    private var beat: Int { 0 }

    func follow() { registrar.access(self, keyPath: \.beat) }
    func willChange() { registrar.willSet(self, keyPath: \.beat) }
    func didChange() { registrar.didSet(self, keyPath: \.beat) }
}
