import UIKit

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { ShakeToUndo.offer(from: self) }
        super.motionEnded(motion, with: event)
    }
}

/// Shows the system undo prompt for dashboard edits when the phone is shaken.
/// A focused text field keeps its own typing undo.
enum ShakeToUndo {
    static weak var undoManager: UndoManager?

    static func offer(from window: UIWindow) {
        guard UIAccessibility.isShakeToUndoEnabled, let undoManager,
              undoManager.canUndo || undoManager.canRedo,
              !(FirstResponder.current is UITextInput) else { return }
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is UIAlertController) else { return }
        let title = undoManager.canUndo ? undoManager.undoMenuItemTitle : undoManager.redoMenuItemTitle
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if undoManager.canUndo && undoManager.canRedo {
            alert.addAction(UIAlertAction(title: String(localized: "Redo"), style: .default) { _ in undoManager.redo() })
        }
        if undoManager.canUndo {
            let undo = UIAlertAction(title: String(localized: "Undo"), style: .default) { _ in undoManager.undo() }
            alert.addAction(undo)
            alert.preferredAction = undo
        } else {
            let redo = UIAlertAction(title: String(localized: "Redo"), style: .default) { _ in undoManager.redo() }
            alert.addAction(redo)
            alert.preferredAction = redo
        }
        top.present(alert, animated: true)
    }
}

private final class FirstResponder: NSObject {
    private static weak var found: UIResponder?

    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.reportFirstResponder), to: nil, from: nil, for: nil)
        return found
    }

    static func report(_ responder: UIResponder) { found = responder }
}

private extension UIResponder {
    @objc func reportFirstResponder() { FirstResponder.report(self) }
}
