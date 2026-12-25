import SwiftUI

/// A label and a value. Stacks the two at accessibility text sizes so neither
/// truncates.
struct ValueRow: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).foregroundStyle(Color.accessibleSecondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent {
                Text(value).foregroundStyle(Color.accessibleSecondary)
            } label: {
                Text(title)
            }
        }
    }
}

/// A label with an editable value, laid out like a Settings row. Long values
/// wrap instead of being cut off; Return ends editing.
struct FieldRow: View {
    let title: String
    @Binding var text: String
    var prompt = "Not set"
    var secure = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Bool

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .accessibilityHidden(true)
                field
            }
        } else {
            LabeledContent {
                field.multilineTextAlignment(.trailing)
            } label: {
                Text(title).accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var field: some View {
        if secure {
            SecureField(title, text: $text, prompt: Text(prompt))
        } else {
            TextField(title, text: $text, prompt: Text(prompt), axis: .vertical)
                .focused($focused)
                .submitLabel(.done)
                .onChange(of: text) { _, new in
                    guard new.contains("\n") else { return }
                    text = new.replacingOccurrences(of: "\n", with: "")
                    focused = false
                }
        }
    }
}

/// A row button whose label briefly confirms the action, as Stackyard's Copy
/// and Shuffle buttons do.
struct ConfirmingButton: View {
    let title: String
    let doneTitle: String
    let action: () -> Void
    @State private var done = false

    var body: some View {
        Button {
            action()
            done = true
        } label: {
            Text(done ? doneTitle : title)
                .contentTransition(.opacity)
        }
        .sensoryFeedback(.success, trigger: done) { _, new in new }
        .task(id: done) {
            guard done else { return }
            try? await Task.sleep(for: .seconds(1.5))
            done = false
        }
    }
}

/// A fake connection check with Stackyard's status wording.
struct ConnectionTest: View {
    let isConfigured: Bool
    let missingMessage: String
    let successMessage: String
    @State private var status: Status = .untested

    enum Status: Equatable {
        case untested, testing, connected, missing
    }

    var body: some View {
        HStack {
            ValueRow("Connection", value: statusText)
            Spacer(minLength: 8)
            if status == .testing {
                ProgressView()
                    .accessibilityLabel("Testing")
            } else {
                Button("Test") { run() }
                    .buttonStyle(.borderless)
            }
        }
        .sensoryFeedback(trigger: status) { _, new in
            switch new {
            case .connected: .success
            case .missing: .error
            default: nil
            }
        }
    }

    private var statusText: String {
        switch status {
        case .untested: "Not tested"
        case .testing: "Working…"
        case .connected: successMessage
        case .missing: missingMessage
        }
    }

    private func run() {
        guard isConfigured else {
            status = .missing
            return
        }
        status = .testing
        Task {
            try? await Task.sleep(for: .seconds(1))
            status = .connected
        }
    }
}
