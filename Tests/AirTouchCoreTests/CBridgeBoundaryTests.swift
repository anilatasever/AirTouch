import AirTouchCore
import CMultitouchBridge
import Testing

@Suite("CMultitouchBridge Boundary & Sanity Tests")
struct CBridgeBoundaryTests {
    private var defaultDeviceInfo: ATDeviceInfo {
        ATDeviceInfo(
            deviceID: 42,
            familyID: 100,
            surfaceWidth: 11500,
            surfaceHeight: 7500,
            isBuiltIn: true
        )
    }

    private func makeValidTouch(id: Int32 = 1, x: Float = 0.5, y: Float = 0.5, state: Int32 = 4) -> ATMTTouch {
        ATMTTouch(
            frame: 1,
            timestamp: 10.0,
            pathIndex: id,
            state: state,
            fingerID: id,
            handID: 1,
            normalizedVector: ATMTVector(
                position: ATMTPoint(x: x, y: y),
                velocity: ATMTPoint(x: 0.01, y: -0.01)
            ),
            total: 1.5,
            field9: 0,
            angle: 0.2,
            majorAxis: 9.0,
            minorAxis: 7.0,
            absoluteVector: ATMTVector(
                position: ATMTPoint(x: 50, y: 30),
                velocity: ATMTPoint(x: 0, y: 0)
            ),
            field14: 0,
            field15: 0,
            zDensity: 1.0
        )
    }

    @Test("Rejects negative count, oversized count (>16), and nil pointer with positive count")
    func boundaryCountAndNilChecks() {
        var dev = defaultDeviceInfo
        var out = ATRawFrame()
        var touch = makeValidTouch()

        #expect(!at_bridge_validate_and_convert(&touch, -1, &dev, 1.0, 1, &out))
        #expect(!at_bridge_validate_and_convert(&touch, 17, &dev, 1.0, 1, &out))
        #expect(!at_bridge_validate_and_convert(nil, 1, &dev, 1.0, 1, &out))
        #expect(!at_bridge_validate_and_convert(&touch, 1, nil, 1.0, 1, &out))
        #expect(!at_bridge_validate_and_convert(&touch, 1, &dev, 1.0, 1, nil))

        // Zero fingers with nil pointer is valid (all fingers lifted)
        #expect(at_bridge_validate_and_convert(nil, 0, &dev, 1.0, 1, &out))
        #expect(out.count == 0)
    }

    @Test("Accepts bezel edge coordinates [-0.05..1.05] and rejects extreme/NaN/invalid state")
    func runtimeSanityBounds() {
        var dev = defaultDeviceInfo
        var out = ATRawFrame()

        // Slight edge overshoot common on Apple glass bezels must pass
        var edgeTouch = makeValidTouch(x: -0.04, y: 1.03, state: 3)
        #expect(at_bridge_validate_and_convert(&edgeTouch, 1, &dev, 1.0, 1, &out))
        let swiftFrame = TouchFrame(rawFrame: out)
        #expect(swiftFrame.activeCount == 1)
        #expect(swiftFrame.deviceKind == .trackpad)

        // NaN / Inf / extreme coordinates / invalid state must fail
        var nanTouch = makeValidTouch(x: .nan, y: 0.5)
        #expect(!at_bridge_validate_and_convert(&nanTouch, 1, &dev, 1.0, 1, &out))

        var infTouch = makeValidTouch(x: .infinity, y: 0.5)
        #expect(!at_bridge_validate_and_convert(&infTouch, 1, &dev, 1.0, 1, &out))

        var extremeTouch = makeValidTouch(x: 2.5, y: 0.5)
        #expect(!at_bridge_validate_and_convert(&extremeTouch, 1, &dev, 1.0, 1, &out))

        var badState = makeValidTouch(state: 9)
        #expect(!at_bridge_validate_and_convert(&badState, 1, &dev, 1.0, 1, &out))

        var negState = makeValidTouch(state: -1)
        #expect(!at_bridge_validate_and_convert(&negState, 1, &dev, 1.0, 1, &out))

        var badTimestampTouch = makeValidTouch()
        #expect(!at_bridge_validate_and_convert(&badTimestampTouch, 1, &dev, .nan, 1, &out))
    }

    @Test("CoreDock allowlist blocks arbitrary notification strings")
    func coreDockAllowlistBlocksArbitraryNames() {
        #expect(!at_coredock_send_notification(""))
        #expect(!at_coredock_send_notification("com.apple.evil.command"))
    }

    @Test("C bridge palm filter excludes oversized and lower-edge palms from ClickTap finger counts")
    func cBridgePalmFilterExcludesPalms() {
        at_bridge_set_palm_filter(
            ATPalmFilterParams(enabled: true, maxMajorAxis: 22.0, maxMinorAxis: 16.0, edgeExclusionWidth: 0.06)
        )

        var fingertip = ATTouchSample(
            identifier: 1, state: 4, normX: 0.5, normY: 0.5, velX: 0, velY: 0,
            majorAxis: 8.5, minorAxis: 7.0, angle: 0, totalPressure: 1.0
        )
        #expect(!at_bridge_is_palm_sample(&fingertip, false))

        var oversizedPalm = fingertip
        oversizedPalm.majorAxis = 28.0
        #expect(at_bridge_is_palm_sample(&oversizedPalm, false))
        #expect(at_bridge_is_palm_sample(&oversizedPalm, true))

        var edgePalm = fingertip
        edgePalm.normX = 0.03
        edgePalm.normY = 0.20
        edgePalm.majorAxis = 16.0 // > 22.0 * 0.62
        #expect(at_bridge_is_palm_sample(&edgePalm, false))
        // Magic Mouse skips trackpad side-edge strip check
        #expect(!at_bridge_is_palm_sample(&edgePalm, true))

        // Invalid out-of-range params must be ignored cleanly
        at_bridge_set_palm_filter(
            ATPalmFilterParams(enabled: false, maxMajorAxis: .nan, maxMinorAxis: 16.0, edgeExclusionWidth: 0.06)
        )
        #expect(at_bridge_is_palm_sample(&oversizedPalm, false))
    }
}
