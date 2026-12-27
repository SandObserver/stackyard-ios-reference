import SwiftUI

/// Speaks a status message with VoiceOver without moving focus.
func announce(_ text: String) {
    guard !text.isEmpty else { return }
    AccessibilityNotification.Announcement(text).post()
}
