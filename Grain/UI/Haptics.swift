import SwiftUI

/// Discrete state transitions only. Continuous grading, EV and zoom drags stay silent.
extension View {
    func cameraFeedback<Value: Equatable>(_ feedback: SensoryFeedback = .selection, trigger: Value)
        -> some View
    {
        sensoryFeedback(feedback, trigger: trigger) { _, _ in
            UserDefaults.standard.bool(forKey: "haptics")
        }
    }
}
