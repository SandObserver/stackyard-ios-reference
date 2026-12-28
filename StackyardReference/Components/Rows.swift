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

/// A control under its visible name, for sliders that leave no room beside them.
struct StackedRow<Content: View>: View {
    let title: Text
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            title
                .accessibilityHidden(true)
            content
        }
    }
}

/// A label with an editable one-line value, laid out like a Settings row.
struct FieldRow: View {
    let title: String
    @Binding var text: String
    var prompt = String(localized: "Not Set")
    var secure = false
    var chain: FieldChain?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .accessibilityHidden(true)
                field
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(title)
                        .fixedSize()
                        .accessibilityHidden(true)
                    field
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 120, idealWidth: 120, maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                    field
                }
            }
        }
    }

    @ViewBuilder private var field: some View {
        if secure {
            SecureField(title, text: $text, prompt: Text(prompt))
                .chained(chain)
        } else {
            TextField(title, text: $text, prompt: Text(prompt))
                .submitLabel(.done)
                .chained(chain)
        }
    }
}

/// A URL field across the whole row, under a section title, for values too
/// long to share a row with their label.
struct URLFieldSection: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let prompt: String
    var footer: LocalizedStringKey?
    var chain: FieldChain?

    var body: some View {
        Section {
            TextField(title, text: $text, prompt: Text(verbatim: prompt))
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .chained(chain)
        } header: {
            Text(title)
        } footer: {
            if let footer { Text(footer).foregroundStyle(Color.accessibleSecondary) }
        }
    }
}

struct FieldChain {
    let focus: FocusState<Int?>.Binding
    let index: Int
    let next: Int?
}

extension View {
    @ViewBuilder func chained(_ chain: FieldChain?) -> some View {
        if let chain {
            focused(chain.focus, equals: chain.index)
                .submitLabel(chain.next == nil ? .done : .next)
                .onSubmit { chain.focus.wrappedValue = chain.next }
        } else {
            self
        }
    }
}

/// Runs a connection test and shows its result under the button.
struct ConnectionTest: View {
    /// Returns whether the test passed and the line to show.
    let run: () async -> (ok: Bool, message: String)
    @State private var testing = false
    @State private var result: (ok: Bool, message: String)?
    @State private var feedback = 0

    var body: some View {
        Section {
            Button {
                testing = true
                result = nil
                Task {
                    let outcome = await run()
                    result = outcome
                    testing = false
                    feedback += 1
                    announce(outcome.message)
                }
            } label: {
                LabeledContent("Test Connection") {
                    if testing { ProgressView() }
                }
            }
            .disabled(testing)
        } footer: {
            if let result {
                TestResult(ok: result.ok, message: result.message)
            }
        }
        .sensoryFeedback(trigger: feedback) { _, _ in
            guard let result else { return nil }
            return result.ok ? .success : .error
        }
    }
}

/// The line under a test button. The check appears layer by layer on
/// success; the warning shakes once on failure.
struct TestResult: View {
    let ok: Bool
    let message: String
    @State private var shake = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label {
            Text(message)
        } icon: {
            if ok && reduceMotion {
                Image("sy-success")
            } else if ok {
                Image("sy-success").transition(.symbolEffect(.appear.up.byLayer))
            } else {
                Image("sy-warning")
                    .symbolEffect(.wiggle.left, options: .repeat(2), value: shake)
            }
        }
        .foregroundStyle(ok ? Color.success : Color.accessibleRed)
        .task {
            guard !ok, !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(50))
            shake += 1
        }
    }
}
