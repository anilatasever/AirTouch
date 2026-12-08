import CMultitouchBridge
import Foundation

public enum DeviceKind: String, Codable, Sendable, CaseIterable, Hashable {
    case trackpad
    case magicMouse
    case mouse

    public static func classify(
        isBuiltIn: Bool,
        familyID: Int32,
        surfaceWidth: Int32,
        surfaceHeight: Int32
    ) -> DeviceKind {
        if isBuiltIn {
            return .trackpad
        }
        if familyID == 112 || familyID == 113 {
            return .magicMouse
        }
        if surfaceWidth > 0 && surfaceHeight > 0 && surfaceHeight > surfaceWidth {
            return .magicMouse
        }
        return .trackpad
    }
}

public enum TouchPhase: Int32, Sendable, Equatable, Hashable {
    case notTracking = 0
    case startInRange = 1
    case hoverInRange = 2
    case makeTouch = 3
    case touching = 4
    case breakTouch = 5
    case lingerInRange = 6
    case outOfRange = 7

    public var isActive: Bool {
        self == .makeTouch || self == .touching
    }
}

public struct TouchPoint: Sendable, Equatable {
    public var identifier: Int32
    public var phase: TouchPhase
    public var x: Float
    public var y: Float
    public var vx: Float
    public var vy: Float
    public var majorAxis: Float
    public var minorAxis: Float
    public var angle: Float
    public var pressure: Float

    public static let zero = TouchPoint(
        identifier: 0,
        phase: .notTracking,
        x: 0,
        y: 0,
        vx: 0,
        vy: 0,
        majorAxis: 0,
        minorAxis: 0,
        angle: 0,
        pressure: 0
    )

    public init(
        identifier: Int32,
        phase: TouchPhase,
        x: Float,
        y: Float,
        vx: Float = 0,
        vy: Float = 0,
        majorAxis: Float = 8.0,
        minorAxis: Float = 7.0,
        angle: Float = 0,
        pressure: Float = 1.0
    ) {
        self.identifier = identifier
        self.phase = phase
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.majorAxis = majorAxis
        self.minorAxis = minorAxis
        self.angle = angle
        self.pressure = pressure
    }
}

/// Fixed-capacity inline value storage (16 touches max) for zero-allocation hot path.
public struct FixedTouchBuffer: Sendable, Equatable {
    public static let capacity = 16

    private var t0: TouchPoint = .zero
    private var t1: TouchPoint = .zero
    private var t2: TouchPoint = .zero
    private var t3: TouchPoint = .zero
    private var t4: TouchPoint = .zero
    private var t5: TouchPoint = .zero
    private var t6: TouchPoint = .zero
    private var t7: TouchPoint = .zero
    private var t8: TouchPoint = .zero
    private var t9: TouchPoint = .zero
    private var t10: TouchPoint = .zero
    private var t11: TouchPoint = .zero
    private var t12: TouchPoint = .zero
    private var t13: TouchPoint = .zero
    private var t14: TouchPoint = .zero
    private var t15: TouchPoint = .zero

    public private(set) var count: Int = 0

    public init() {}

    public mutating func removeAll() {
        count = 0
    }

    public mutating func append(_ point: TouchPoint) {
        guard count < Self.capacity else { return }
        set(point, at: count)
        count += 1
    }

    public subscript(index: Int) -> TouchPoint {
        get {
            precondition(index >= 0 && index < count, "Touch index out of bounds")
            switch index {
            case 0: return t0
            case 1: return t1
            case 2: return t2
            case 3: return t3
            case 4: return t4
            case 5: return t5
            case 6: return t6
            case 7: return t7
            case 8: return t8
            case 9: return t9
            case 10: return t10
            case 11: return t11
            case 12: return t12
            case 13: return t13
            case 14: return t14
            case 15: return t15
            default: return .zero
            }
        }
        set {
            precondition(index >= 0 && index < count, "Touch index out of bounds")
            set(newValue, at: index)
        }
    }

    private mutating func set(_ value: TouchPoint, at index: Int) {
        switch index {
        case 0: t0 = value
        case 1: t1 = value
        case 2: t2 = value
        case 3: t3 = value
        case 4: t4 = value
        case 5: t5 = value
        case 6: t6 = value
        case 7: t7 = value
        case 8: t8 = value
        case 9: t9 = value
        case 10: t10 = value
        case 11: t11 = value
        case 12: t12 = value
        case 13: t13 = value
        case 14: t14 = value
        case 15: t15 = value
        default: break
        }
    }

    public func toArray() -> [TouchPoint] {
        var result: [TouchPoint] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            result.append(self[i])
        }
        return result
    }
}

public struct TouchFrame: Sendable, Equatable {
    public var deviceID: UInt64
    public var deviceKind: DeviceKind
    public var timestamp: Double
    public var frameNumber: Int32
    public var touches: FixedTouchBuffer

    public init(
        deviceID: UInt64 = 1,
        deviceKind: DeviceKind = .trackpad,
        timestamp: Double,
        frameNumber: Int32 = 0,
        touches: FixedTouchBuffer = FixedTouchBuffer()
    ) {
        self.deviceID = deviceID
        self.deviceKind = deviceKind
        self.timestamp = timestamp
        self.frameNumber = frameNumber
        self.touches = touches
    }

    public init(
        deviceID: UInt64 = 1,
        deviceKind: DeviceKind = .trackpad,
        timestamp: Double,
        frameNumber: Int32 = 0,
        points: [TouchPoint]
    ) {
        var buffer = FixedTouchBuffer()
        for p in points.prefix(FixedTouchBuffer.capacity) {
            buffer.append(p)
        }
        self.init(
            deviceID: deviceID,
            deviceKind: deviceKind,
            timestamp: timestamp,
            frameNumber: frameNumber,
            touches: buffer
        )
    }

    public init(rawFrame: ATRawFrame) {
        self.deviceID = rawFrame.deviceID
        self.deviceKind = DeviceKind.classify(
            isBuiltIn: rawFrame.isBuiltIn,
            familyID: rawFrame.familyID,
            surfaceWidth: rawFrame.surfaceWidth,
            surfaceHeight: rawFrame.surfaceHeight
        )
        self.timestamp = rawFrame.timestamp
        self.frameNumber = rawFrame.frameNumber
        var buffer = FixedTouchBuffer()
        let clampedCount = max(0, min(Int(rawFrame.count), FixedTouchBuffer.capacity))
        withUnsafePointer(to: rawFrame.touches) { tuplePtr in
            tuplePtr.withMemoryRebound(to: ATTouchSample.self, capacity: FixedTouchBuffer.capacity) { samples in
                for i in 0..<clampedCount {
                    let s = samples[i]
                    let phase = TouchPhase(rawValue: s.state) ?? .notTracking
                    buffer.append(
                        TouchPoint(
                            identifier: s.identifier,
                            phase: phase,
                            x: s.normX,
                            y: s.normY,
                            vx: s.velX,
                            vy: s.velY,
                            majorAxis: s.majorAxis,
                            minorAxis: s.minorAxis,
                            angle: s.angle,
                            pressure: s.totalPressure
                        )
                    )
                }
            }
        }
        self.touches = buffer
    }

    public var activeCount: Int {
        var n = 0
        for i in 0..<touches.count where touches[i].phase.isActive {
            n += 1
        }
        return n
    }
}

public struct AttachedDevice: Sendable, Equatable, Identifiable {
    public var id: UInt64 { deviceID }
    public let deviceID: UInt64
    public let deviceKind: DeviceKind
    public let familyID: Int32
    public let surfaceWidth: Int32
    public let surfaceHeight: Int32
    public let isBuiltIn: Bool

    public init(info: ATDeviceInfo) {
        self.deviceID = info.deviceID
        self.familyID = info.familyID
        self.surfaceWidth = info.surfaceWidth
        self.surfaceHeight = info.surfaceHeight
        self.isBuiltIn = info.isBuiltIn
        self.deviceKind = DeviceKind.classify(
            isBuiltIn: info.isBuiltIn,
            familyID: info.familyID,
            surfaceWidth: info.surfaceWidth,
            surfaceHeight: info.surfaceHeight
        )
    }
}
