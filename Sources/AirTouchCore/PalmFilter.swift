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

/// Fixed-capacity inline storage (16 touch IDs max) for zero-allocation palm-drop tracking.
public struct FixedTouchIDBuffer: Sendable, Equatable {
    public static let capacity = 16

    private var i0: Int32 = -1
    private var i1: Int32 = -1
    private var i2: Int32 = -1
    private var i3: Int32 = -1
    private var i4: Int32 = -1
    private var i5: Int32 = -1
    private var i6: Int32 = -1
    private var i7: Int32 = -1
    private var i8: Int32 = -1
    private var i9: Int32 = -1
    private var i10: Int32 = -1
    private var i11: Int32 = -1
    private var i12: Int32 = -1
    private var i13: Int32 = -1
    private var i14: Int32 = -1
    private var i15: Int32 = -1

    public private(set) var count: Int = 0

    public init() {}

    public mutating func append(_ id: Int32) {
        guard count < Self.capacity else { return }
        switch count {
        case 0: i0 = id
        case 1: i1 = id
        case 2: i2 = id
        case 3: i3 = id
        case 4: i4 = id
        case 5: i5 = id
        case 6: i6 = id
        case 7: i7 = id
        case 8: i8 = id
        case 9: i9 = id
        case 10: i10 = id
        case 11: i11 = id
        case 12: i12 = id
        case 13: i13 = id
        case 14: i14 = id
        case 15: i15 = id
        default: break
        }
        count += 1
    }

    public func contains(_ id: Int32) -> Bool {
        for idx in 0..<count {
            let val: Int32
            switch idx {
            case 0: val = i0
            case 1: val = i1
            case 2: val = i2
            case 3: val = i3
            case 4: val = i4
            case 5: val = i5
            case 6: val = i6
            case 7: val = i7
            case 8: val = i8
            case 9: val = i9
            case 10: val = i10
            case 11: val = i11
            case 12: val = i12
            case 13: val = i13
            case 14: val = i14
            case 15: val = i15
            default: val = -1
            }
            if val == id { return true }
        }
        return false
    }
}

public struct FilteredTouchFrame: Sendable, Equatable {
    public var frame: TouchFrame
    public var rejectedPalmCount: Int
    public var rejectedPalmIDs: FixedTouchIDBuffer
    public var isTypingSuppressed: Bool

    public init(
        frame: TouchFrame,
        rejectedPalmCount: Int,
        rejectedPalmIDs: FixedTouchIDBuffer = FixedTouchIDBuffer(),
        isTypingSuppressed: Bool
    ) {
        self.frame = frame
        self.rejectedPalmCount = rejectedPalmCount
        self.rejectedPalmIDs = rejectedPalmIDs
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
                rejectedPalmIDs: FixedTouchIDBuffer(),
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
        var rejectedIDs = FixedTouchIDBuffer()
        var rejected = 0

        for i in 0..<frame.touches.count {
            let point = frame.touches[i]
            if isPalmContact(point, deviceKind: frame.deviceKind) {
                rejected += 1
                if point.phase.isActive {
                    rejectedIDs.append(point.identifier)
                }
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
            rejectedPalmIDs: rejectedIDs,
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
