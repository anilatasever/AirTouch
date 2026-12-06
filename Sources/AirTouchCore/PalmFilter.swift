import Foundation

public struct PalmRejectionConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var maxMajorAxis: Float
    public var maxMinorAxis: Float
    public var edgeExclusionWidth: Float
    public var typingGuardSeconds: Double

    public static let `default` = PalmRejectionConfig(
        enabled: true,
        maxMajorAxis: 22.0,
        maxMinorAxis: 16.0,
        edgeExclusionWidth: 0.06,
        typingGuardSeconds: 0.25
    )

    public init(
        enabled: Bool = true,
        maxMajorAxis: Float = 22.0,
        maxMinorAxis: Float = 16.0,
        edgeExclusionWidth: Float = 0.06,
        typingGuardSeconds: Double = 0.25
    ) {
        self.enabled = enabled
        self.maxMajorAxis = maxMajorAxis
        self.maxMinorAxis = maxMinorAxis
        self.edgeExclusionWidth = edgeExclusionWidth
        self.typingGuardSeconds = typingGuardSeconds
    }

    public var isValid: Bool {
        maxMajorAxis.isFinite && maxMajorAxis >= 6.0 && maxMajorAxis <= 80.0 &&
        maxMinorAxis.isFinite && maxMinorAxis >= 4.0 && maxMinorAxis <= 60.0 &&
        edgeExclusionWidth.isFinite && edgeExclusionWidth >= 0.0 && edgeExclusionWidth <= 0.25 &&
        typingGuardSeconds.isFinite && typingGuardSeconds >= 0.0 && typingGuardSeconds <= 2.0
    }
}

public struct FilteredTouchFrame: Sendable, Equatable {
    public var frame: TouchFrame
    public var rejectedPalmCount: Int
    public var isTypingSuppressed: Bool

    public init(frame: TouchFrame, rejectedPalmCount: Int, isTypingSuppressed: Bool) {
        self.frame = frame
        self.rejectedPalmCount = rejectedPalmCount
        self.isTypingSuppressed = isTypingSuppressed
    }
}

/// Filters resting palms (ellipse axes + lower side edge zones) and detects active typing windows
/// using CoreGraphics idle time (no keyboard tapping required).
public struct PalmFilter: Sendable {
    public var config: PalmRejectionConfig

    public init(config: PalmRejectionConfig = .default) {
        self.config = config
    }

    public func filter(
        frame: TouchFrame,
        secondsSinceLastKeyDown: Double?
    ) -> FilteredTouchFrame {
        guard config.enabled else {
            return FilteredTouchFrame(
                frame: frame,
                rejectedPalmCount: 0,
                isTypingSuppressed: false
            )
        }

        let typingSuppressed: Bool
        if let sinceKey = secondsSinceLastKeyDown,
           sinceKey.isFinite,
           sinceKey >= 0,
           config.typingGuardSeconds > 0 {
            typingSuppressed = sinceKey < config.typingGuardSeconds
        } else {
            typingSuppressed = false
        }

        // Magic Mouse is held in hand and has much smaller surface; only apply oversized-ellipse guard.
        var kept = FixedTouchBuffer()
        var rejected = 0

        for i in 0..<frame.touches.count {
            let point = frame.touches[i]
            if isPalmContact(point, deviceKind: frame.deviceKind) {
                rejected += 1
                continue
            }
            kept.append(point)
        }

        let cleanFrame = TouchFrame(
            deviceID: frame.deviceID,
            deviceKind: frame.deviceKind,
            timestamp: frame.timestamp,
            frameNumber: frame.frameNumber,
            touches: kept
        )
        return FilteredTouchFrame(
            frame: cleanFrame,
            rejectedPalmCount: rejected,
            isTypingSuppressed: typingSuppressed
        )
    }

    public func isPalmContact(_ point: TouchPoint, deviceKind: DeviceKind) -> Bool {
        if point.majorAxis > config.maxMajorAxis || point.minorAxis > config.maxMinorAxis {
            return true
        }
        if deviceKind == .trackpad && config.edgeExclusionWidth > 0 {
            let inSideEdge = point.x < config.edgeExclusionWidth || point.x > (1.0 - config.edgeExclusionWidth)
            // Lower side strips on M1 Air are where palms rest during typing.
            // Crisp fingertip corner taps have smaller ellipse axes and pass through.
            let inLowerZone = point.y < 0.48
            let wideEdgeTouch = point.majorAxis > (config.maxMajorAxis * 0.62)
            if inSideEdge && inLowerZone && wideEdgeTouch {
                return true
            }
        }
        return false
    }
}
