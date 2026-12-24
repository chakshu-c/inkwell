import AppKit
import InkwellCore
import SwiftUI
import UniformTypeIdentifiers

/// Adds studying done away from the timer, or corrects a session.
struct SessionForm: View {
    enum Purpose: Identifiable {
        case add
        case edit(StudySession)

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let session): return session.id.uuidString
            }
        }
    }

    let purpose: Purpose
    let log: StudyLog

    @Environment(\.dismiss) private var dismiss
    @State private var subjectID: UUID
    @State private var aim: String
    @State private var outcome: Outcome?
    @State private var start: Date
    @State private var minutes: Int
    @State private var error: String?

    private let originalStart: Date
    private let originalMinutes: Int

    init(purpose: Purpose, log: StudyLog, defaultSubject: UUID) {
        self.purpose = purpose
        self.log = log
        switch purpose {
        case .add:
            originalMinutes = 60
            originalStart = Date().addingTimeInterval(-3600)
            _subjectID = State(initialValue: defaultSubject)
            _aim = State(initialValue: "")
            _outcome = State(initialValue: nil)
        case .edit(let session):
            originalMinutes = max(1, Int((session.seconds / 60).rounded()))
            originalStart = session.start
            _subjectID = State(initialValue: session.subjectID)
            _aim = State(initialValue: session.aim ?? "")
            _outcome = State(initialValue: session.outcome)
        }
        _start = State(initialValue: originalStart)
        _minutes = State(initialValue: originalMinutes)
    }

    private var isAdding: Bool {
        if case .add = purpose { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isAdding ? "Add time" : "Edit session").font(.title2.bold())
                if isAdding { Text("For studying you did without the timer.").foregroundStyle(.secondary) }
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Subject").gridColumnAlignment(.trailing)
                    Picker("Subject", selection: $subjectID) {
                        ForEach(choices) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    Text("Working on")
                    TextField("Working on", text: $aim, prompt: Text("Optional")).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 240)
                }
                if !trimmedAim.isEmpty {
                    GridRow {
                        Text("How it went")
                        Picker("How it went", selection: $outcome) {
                            Text("Not said").tag(Outcome?.none)
                            ForEach(Outcome.allCases, id: \.self) { Text($0.name).tag(Outcome?.some($0)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                GridRow {
                    Text("Started")
                    HStack(spacing: 8) {
                        DatePicker("Date", selection: $start, displayedComponents: .date).labelsHidden().fixedSize()
                        DatePicker("Time", selection: $start, displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
                    }
                    // With arrows beside it, macOS cuts off the end of the date.
                    .datePickerStyle(.field)
                }
                GridRow {
                    Text("Length")
                    MinutesField("Length", minutes: $minutes, range: 1...1440)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isAdding ? "Add time" : "Save changes", action: save).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .onChange(of: start) { error = nil }
        .onChange(of: minutes) { error = nil }
    }

    /// An archived subject still shows when it's the one this session has.
    private var choices: [Subject] { log.subjects.filter { !$0.isArchived || $0.id == subjectID } }

    private var trimmedAim: String { aim.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        let seconds = TimeInterval(minutes * 60)
        let timesChanged = isAdding || start != originalStart || minutes != originalMinutes
        if timesChanged, start.addingTimeInterval(seconds) > Date().addingTimeInterval(60) {
            error = "That would end in the future. Choose an earlier start or a shorter length."
            return
        }
        switch purpose {
        case .add:
            var session = StudySession(subjectID: subjectID, segments: [Segment(start: start, seconds: seconds)], addedByHand: true)
            describe(&session)
            log.add(session)
        case .edit(var session):
            describe(&session)
            if timesChanged { session.segments = [Segment(start: start, seconds: seconds)] }
            log.update(session)
        }
        dismiss()
    }

    private func describe(_ session: inout StudySession) {
        session.subjectID = subjectID
        session.aim = trimmedAim.isEmpty ? nil : trimmedAim
        session.outcome = trimmedAim.isEmpty ? nil : outcome
    }
}

/// Minutes you can type or step through, kept within a sensible range.
struct MinutesField: View {
    let label: String
    @Binding var minutes: Int
    let range: ClosedRange<Int>
    var step = 1
    var unit = "min"

    init(_ label: String, minutes: Binding<Int>, range: ClosedRange<Int>, step: Int = 1, unit: String = "min") {
        self.label = label
        _minutes = minutes
        self.range = range
        self.step = step
        self.unit = unit
    }

    var body: some View {
        let kept = Binding(get: { minutes }, set: { minutes = min(max($0, range.lowerBound), range.upperBound) })
        HStack(spacing: 6) {
            TextField(label, value: kept, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 58)
            Text(unit).foregroundStyle(.secondary)
            Stepper(label, value: kept, in: range, step: step).labelsHidden()
        }
        .textFieldStyle(.roundedBorder)
    }
}
