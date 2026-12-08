import AirTouchCore
import AppKit

@MainActor
public enum HapticFeedback {
    public static func performTriggerPulse(strength: HapticStrength = .medium) {
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch strength {
        case .light:
            pattern = .generic
        case .medium:
            pattern = .alignment
        case .strong:
            pattern = .levelChange
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
