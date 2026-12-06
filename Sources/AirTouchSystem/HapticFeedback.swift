import AppKit

@MainActor
public enum HapticFeedback {
    public static func performTriggerPulse() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
