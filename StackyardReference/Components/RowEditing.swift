import SwiftUI

/// Moves a row one place without dragging. Nil at the ends of the list.
struct RowMove {
    var up: (() -> Void)?
    var down: (() -> Void)?
}

extension View {
    /// Menu and VoiceOver actions for rows that can otherwise only be dragged
    /// or swiped.
    func rowEditing(move: RowMove?, delete: @escaping () -> Void) -> some View {
        modifier(RowEditing(move: move, delete: delete))
    }
}

private struct RowEditing: ViewModifier {
    let move: RowMove?
    let delete: () -> Void

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let move {
                    RowMoveButtons(move: move)
                }
                Button(role: .destructive, action: delete) { Label("Delete", systemImage: "trash") }
            }
            .accessibilityActions {
                if let up = move?.up { Button("Move Up", action: up) }
                if let down = move?.down { Button("Move Down", action: down) }
            }
    }
}

/// Move Up and Move Down, off at the ends of the list.
struct RowMoveButtons: View {
    let move: RowMove

    var body: some View {
        Button { move.up?() } label: { Label("Move Up", systemImage: "arrow.up") }
            .disabled(move.up == nil)
        Button { move.down?() } label: { Label("Move Down", systemImage: "arrow.down") }
            .disabled(move.down == nil)
    }
}
