import Carbon.HIToolbox
import Dependencies
import Foundation

/// The push-to-talk values releases up to 2.11 stored, read raw because a `KeyboardShortcuts.Name` with a default writes that default when it is created.
struct LegacyShortcutDefaults: Hashable, Sendable {
    enum Combo: Hashable, Sendable {
        case absent
        case cleared
        case stored(String)
        case unreadable
    }

    var triggerMode: String?
    var doubleTapKey: Data?
    var combo: Combo
}

extension LegacyShortcutDefaults {
    init(_ store: UserDefaults) {
        triggerMode = store.object(forKey: "shortcut_trigger_mode") as? String
        doubleTapKey = store.data(forKey: "double_tap_key")
        combo = Combo(store.object(forKey: "KeyboardShortcuts_pushToTalk"))
    }
}

extension LegacyShortcutDefaults.Combo {
    /// The vendored package stores a JSON string for a shortcut, and `false` once a shortcut with a default is cleared.
    init(_ value: Any?) {
        self = switch value {
        case nil: .absent
        case let json as String: .stored(json)
        case let enabled as Bool where !enabled: .cleared
        default: .unreadable
        }
    }
}

extension ShortcutSetting {
    static var legacyPushToTalk: Self {
        @Dependency(\.defaultAppStorage) var store
        return Self(legacy: LegacyShortcutDefaults(store))
    }

    static var legacyPasteLast: Self {
        @Dependency(\.defaultAppStorage) var store
        return Self(legacyCombo: LegacyShortcutDefaults.Combo(store.object(forKey: "KeyboardShortcuts_pasteLastTranscription")))
    }

    init(legacy: LegacyShortcutDefaults) {
        self = switch (legacy.triggerMode, legacy.combo) {
        case ("doubleTap", _): Self.migrating(doubleTapKey: legacy.doubleTapKey)
        case (_, .absent): .optionSpace
        case let (_, combo): Self(legacyCombo: combo)
        }
    }

    init(legacyCombo combo: LegacyShortcutDefaults.Combo) {
        guard case let .stored(json) = combo,
              let shortcut = try? JSONDecoder().decode(LegacyCombo.self, from: Data(json.utf8)),
              let chord = KeyChord(carbonKeyCode: shortcut.carbonKeyCode, carbonModifiers: shortcut.carbonModifiers)
        else {
            self = .off
            return
        }
        self = .on(.chord(chord))
    }

    private static let optionSpace = Self.on(.chord(KeyChord(modifiers: ModifierSet(option: .either), key: .space)))

    private static func migrating(doubleTapKey data: Data?) -> Self {
        guard let data,
              let stored = try? JSONDecoder().decode(LegacyDoubleTapKey.self, from: data),
              let key = SingleKey(legacyKeyCode: stored.keyCode)
        else { return .off }
        return .on(.doubleTap(key))
    }
}

extension KeyChord {
    init?(carbonKeyCode: Int, carbonModifiers flags: Int) {
        guard let key = UInt16(exactly: carbonKeyCode).flatMap(KeyCode.init(rawValue:)) else { return nil }
        let modifiers = ModifierSet(
            control: flags & controlKey != 0 ? .either : nil,
            option: flags & optionKey != 0 ? .either : nil,
            shift: flags & shiftKey != 0 ? .either : nil,
            command: flags & cmdKey != 0 ? .either : nil
        )
        self.init(modifiers: modifiers, key: key)
    }
}

extension SingleKey {
    init?(legacyKeyCode: Int) {
        guard let code = UInt16(exactly: legacyKeyCode) else { return nil }
        if let modifier = ModifierKey(keyCode: code) {
            self = .eitherSide(of: modifier)
        } else if let key = KeyCode(rawValue: code) {
            self = .key(key)
        } else {
            return nil
        }
    }
}

private struct LegacyCombo: Decodable {
    let carbonKeyCode: Int
    let carbonModifiers: Int
}

private struct LegacyDoubleTapKey: Decodable {
    let keyCode: Int
    let isModifier: Bool
}

private extension SingleKey {
    static func eitherSide(of modifier: ModifierKey) -> Self {
        switch modifier {
        case .leftControl, .rightControl: .modifier(.control, .either)
        case .leftOption, .rightOption: .modifier(.option, .either)
        case .leftShift, .rightShift: .modifier(.shift, .either)
        case .leftCommand, .rightCommand: .modifier(.command, .either)
        case .function: .function
        }
    }
}
