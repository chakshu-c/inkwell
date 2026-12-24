import InkwellCore
import SwiftUI

extension Outcome {
    var name: String {
        switch self {
        case .done: return "Done"
        case .partly: return "Some of it"
        case .notYet: return "Not yet"
        }
    }

    var symbol: String {
        switch self {
        case .done: return "checkmark"
        case .partly: return "circle.lefthalf.filled"
        case .notYet: return "arrow.uturn.right"
        }
    }
}

/// What's in the field right now. The same words show wherever there is a field, and pressing
/// Start anywhere uses them.
@MainActor
final class AimDraft: ObservableObject {
    @Published var text = ""
}

/// Where you type what you're working on.
struct AimField: View {
    let model: AppModel
    let theme: InkTheme
    var fontSize: CGFloat = 16
    /// The full screen and the corner put the cursor here when the timer asks. The window,
    /// which may be open at the same time, leaves that to them.
    var answersQuestions = true

    @ObservedObject private var draft: AimDraft
    @ObservedObject private var asking: AppModel
    @FocusState private var isFocused: Bool

    init(model: AppModel, theme: InkTheme, fontSize: CGFloat = 16, answersQuestions: Bool = true) {
        self.model = model
        self.theme = theme
        self.fontSize = fontSize
        self.answersQuestions = answersQuestions
        draft = model.draft
        asking = model
    }

    var body: some View {
        let question = model.settings.aimQuestion
        HStack(spacing: 8) {
            TextField(question, text: $draft.text, prompt: Text(question).foregroundStyle(theme.onPlate.color.opacity(0.5)))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(.system(size: fontSize, weight: .semibold))
                .focused($isFocused)
                .onSubmit { model.answer(draft.text) }
                .onExitCommand { model.stopAsking() }
                .accessibilityLabel(question)
            if !recent.isEmpty {
                Menu {
                    ForEach(recent, id: \.self) { aim in
                        Button(aim) {
                            draft.text = aim
                            if model.question == nil { model.setAim(aim) }
                        }
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: fontSize * 0.85, weight: .medium))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(0.65)
                .help("Something you worked on before")
                .accessibilityLabel("Something you worked on before")
            }
        }
        .onChange(of: isFocused) {
            // Clicking away keeps what you typed.
            if !isFocused, model.question == nil { model.setAim(draft.text) }
        }
        .onAppear(perform: takeCursor)
        .onChange(of: asking.question?.number) { takeCursor() }
    }

    private var recent: [String] { model.log.recentAims(9).filter { $0 != model.settings.aim }.prefix(8).map { $0 } }

    private func takeCursor() {
        guard answersQuestions, model.question != nil else { return }
        // The window it's in may only just be getting the keyboard.
        DispatchQueue.main.async { isFocused = true }
    }
}

/// "Did you finish this?" and three answers.
struct ReviewQuestion: View {
    let model: AppModel
    let review: AppModel.Review
    let theme: InkTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Did you finish this?").font(.system(size: 13)).opacity(0.75)
                    Text(review.aim).font(.system(size: 16, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button { model.dismissReview() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(0.6)
                .help("Leave it blank")
                .accessibilityLabel("Leave it blank")
            }
            HStack(spacing: 6) {
                ForEach(Outcome.allCases, id: \.self) { outcome in
                    Button { model.report(outcome) } label: { Text(outcome.name).frame(maxWidth: .infinity) }
                        .buttonStyle(PlateButtonStyle(theme: theme, isProminent: outcome == .done, isSelected: true, height: 34, sidePadding: 8, fontSize: 14))
                }
            }
        }
    }
}
