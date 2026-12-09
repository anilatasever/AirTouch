import Foundation

/// Curated, macOS-conflict-free workflow preset packs that users can merge in one click.
/// All presets exclusively use built-in safe actions (zero external executables/URLs/shortcuts).
public enum AirTouchPreset: String, CaseIterable, Identifiable, Sendable {
    case browserPower
    case windowTiling
    case developer
    case mediaDesk

    public var id: String { rawValue }

    public var localizationTitleKey: String {
        "preset.\(rawValue).title"
    }

    public var localizationSubtitleKey: String {
        "preset.\(rawValue).subtitle"
    }

    public var symbolName: String {
        switch self {
        case .browserPower: return "safari.fill"
        case .windowTiling: return "macwindow.on.rectangle"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .mediaDesk: return "music.note"
        }
    }

    public func rules(preferEnglish: Bool) -> [GestureRule] {
        switch self {
        case .browserPower:
            return [
                GestureRule(
                    name: preferEnglish ? "3-Finger Tap → Middle Click" : "3 Parmak Tap → Orta Tık",
                    trigger: .trackpadTap(fingers: 3),
                    action: .mouseClick(.middle)
                ),
                GestureRule(
                    name: preferEnglish ? "TipTap Left → Previous Tab" : "TipTap Sol → Önceki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .left),
                    action: .browser(.previousTab)
                ),
                GestureRule(
                    name: preferEnglish ? "TipTap Right → Next Tab" : "TipTap Sağ → Sonraki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .right),
                    action: .browser(.nextTab)
                ),
                GestureRule(
                    name: preferEnglish ? "3-Finger Pinch In → Close Tab" : "3 Parmak Kıstır → Sekmeyi Kapat",
                    trigger: .trackpadPinch(fingers: 3, direction: .in),
                    action: .browser(.closeTab)
                ),
                GestureRule(
                    name: preferEnglish ? "3-Finger Spread Out → Reopen Tab" : "3 Parmak Aç → Kapanan Sekmeyi Aç",
                    trigger: .trackpadPinch(fingers: 3, direction: .out),
                    action: .browser(.reopenClosedTab)
                ),
                GestureRule(
                    name: preferEnglish ? "⌃ + 2-Finger Tap → Browser Back" : "⌃ + 2 Parmak Tap → Tarayıcı Geri",
                    trigger: .trackpadTap(fingers: 2),
                    action: .mouseClick(.backButton),
                    requiredModifiers: [.control]
                )
            ]

        case .windowTiling:
            return [
                GestureRule(
                    name: preferEnglish ? "⌥ + 3-Finger Left → Left Half" : "⌥ + 3 Parmak Sol → Sol Yarı",
                    trigger: .trackpadSwipe(fingers: 3, direction: .left),
                    action: .window(.leftHalf),
                    requiredModifiers: [.option]
                ),
                GestureRule(
                    name: preferEnglish ? "⌥ + 3-Finger Right → Right Half" : "⌥ + 3 Parmak Sağ → Sağ Yarı",
                    trigger: .trackpadSwipe(fingers: 3, direction: .right),
                    action: .window(.rightHalf),
                    requiredModifiers: [.option]
                ),
                GestureRule(
                    name: preferEnglish ? "⌥ + 3-Finger Up → Maximize" : "⌥ + 3 Parmak Yukarı → Büyüt",
                    trigger: .trackpadSwipe(fingers: 3, direction: .up),
                    action: .window(.maximize),
                    requiredModifiers: [.option]
                ),
                GestureRule(
                    name: preferEnglish ? "⌥ + 3-Finger Down → Center Window" : "⌥ + 3 Parmak Aşağı → Ortala",
                    trigger: .trackpadSwipe(fingers: 3, direction: .down),
                    action: .window(.center),
                    requiredModifiers: [.option]
                ),
                GestureRule(
                    name: preferEnglish ? "4-Finger Tap → Maximize Window" : "4 Parmak Tap → Pencereyi Büyüt",
                    trigger: .trackpadTap(fingers: 4),
                    action: .window(.maximize)
                ),
                GestureRule(
                    name: preferEnglish ? "4-Finger Hold → Undo Window Layout" : "4 Parmak Bas-Tut → Düzeni Geri Al",
                    trigger: .trackpadHold(fingers: 4),
                    action: .window(.undo)
                )
            ]

        case .developer:
            return [
                GestureRule(
                    name: preferEnglish ? "TipTap Left → Previous Tab" : "TipTap Sol → Önceki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .left),
                    action: .browser(.previousTab)
                ),
                GestureRule(
                    name: preferEnglish ? "TipTap Right → Next Tab" : "TipTap Sağ → Sonraki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .right),
                    action: .browser(.nextTab)
                ),
                GestureRule(
                    name: preferEnglish ? "2+1 TipTap Left → Left Half" : "2+1 TipTap Sol → Sol Yarı",
                    trigger: .trackpadTipTap(restingFingers: 2, side: .left),
                    action: .window(.leftHalf)
                ),
                GestureRule(
                    name: preferEnglish ? "2+1 TipTap Right → Right Half" : "2+1 TipTap Sağ → Sağ Yarı",
                    trigger: .trackpadTipTap(restingFingers: 2, side: .right),
                    action: .window(.rightHalf)
                ),
                GestureRule(
                    name: preferEnglish ? "4-Finger Click → Spotlight" : "4 Parmak Tık → Spotlight",
                    trigger: .trackpadClick(fingers: 4),
                    action: .desktop(.spotlight)
                ),
                GestureRule(
                    name: preferEnglish ? "5-Finger Tap → Lock Screen" : "5 Parmak Tap → Ekranı Kilitle",
                    trigger: .trackpadTap(fingers: 5),
                    action: .desktop(.lockScreen)
                )
            ]

        case .mediaDesk:
            return [
                GestureRule(
                    name: preferEnglish ? "3-Finger Rotate CW → Volume Up" : "3 Parmak Saat Yönü → Sesi Aç",
                    trigger: .trackpadRotate(fingers: 3, direction: .clockwise),
                    action: .media(.volumeUp)
                ),
                GestureRule(
                    name: preferEnglish ? "3-Finger Rotate CCW → Volume Down" : "3 Parmak Tersi → Sesi Kıs",
                    trigger: .trackpadRotate(fingers: 3, direction: .counterClockwise),
                    action: .media(.volumeDown)
                ),
                GestureRule(
                    name: preferEnglish ? "3-Finger Hold → Play / Pause" : "3 Parmak Bas-Tut → Oynat / Duraklat",
                    trigger: .trackpadHold(fingers: 3),
                    action: .media(.playPause)
                ),
                GestureRule(
                    name: preferEnglish ? "Top-Right Corner Click → Mute" : "Sağ Üst Köşe Tık → Sessize Al",
                    trigger: .trackpadCornerClick(corner: .topRight),
                    action: .media(.mute)
                ),
                GestureRule(
                    name: preferEnglish ? "Top-Left Corner Click → Show Desktop" : "Sol Üst Köşe Tık → Masaüstünü Göster",
                    trigger: .trackpadCornerClick(corner: .topLeft),
                    action: .desktop(.showDesktop)
                )
            ]
        }
    }

    /// Merges non-duplicate preset rules into `config`, preserving existing user rules and enforcing validation.
    public static func apply(
        _ preset: AirTouchPreset,
        into config: AirTouchConfig,
        preferEnglish: Bool
    ) throws -> (config: AirTouchConfig, addedCount: Int) {
        struct TriggerKey: Hashable {
            let trigger: GestureTrigger
            let modifiers: KeyModifiers
            let scope: String?
        }

        var updated = config
        var existingKeys = Set(updated.rules.map {
            TriggerKey(trigger: $0.trigger, modifiers: $0.requiredModifiers, scope: $0.appBundleID)
        })

        var added = 0
        for rule in preset.rules(preferEnglish: preferEnglish) {
            let key = TriggerKey(trigger: rule.trigger, modifiers: rule.requiredModifiers, scope: rule.appBundleID)
            if !existingKeys.contains(key) {
                updated.rules.append(rule)
                existingKeys.insert(key)
                added += 1
            }
        }

        if preset == .windowTiling {
            updated.dragToSnapEnabled = true
        }

        try updated.validate()
        return (updated, added)
    }
}
