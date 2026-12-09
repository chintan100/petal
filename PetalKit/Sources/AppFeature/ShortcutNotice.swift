import Shared
import ShortcutClient

public enum ShortcutNotice: Equatable, Sendable {
    case needsAccessibility
    case notListening
    case hotKeyRefused
    case secureInputStopsShortcut
    case secureInputHidesOtherKeys
    case keyReachesFrontApp
    case fnChangesInputSource
    case fnShowsEmoji
    case fnStartsDictation

    public var message: String {
        switch self {
        case .needsAccessibility: "This shortcut needs Accessibility access."
        case .notListening: "Petal could not listen for this shortcut."
        case .hotKeyRefused: "macOS did not accept this shortcut. Choose another one."
        case .secureInputStopsShortcut: "This shortcut does not work while a password field or Secure Keyboard Entry is active."
        case .secureInputHidesOtherKeys: "While a password field or Secure Keyboard Entry is active, this shortcut also starts dictation when pressed with another key."
        case .keyReachesFrontApp: "Without Accessibility access, the app you are using also receives this shortcut."
        case .fnChangesInputSource: "Pressing fn also changes the input source. Change “Press 🌐︎ key to” in System Settings > Keyboard."
        case .fnShowsEmoji: "Pressing fn also opens Emoji & Symbols. Change “Press 🌐︎ key to” in System Settings > Keyboard."
        case .fnStartsDictation: "Pressing fn twice also starts macOS Dictation. Change “Press 🌐︎ key to” in System Settings > Keyboard."
        }
    }
}

struct ShortcutFacts: Equatable, Sendable {
    var trigger: ShortcutTrigger?
    var health: ShortcutHealth?
    var isSecureInputEnabled = false
    var globeKeyAction: GlobeKeyAction?
}

extension ShortcutNotice {
    init?(_ facts: ShortcutFacts) {
        guard let trigger = facts.trigger, let health = facts.health else { return nil }
        switch health {
        case .needsPermission: self = .needsAccessibility
        case .notListening: self = .notListening
        case .hotKeyRefused: self = .hotKeyRefused
        case .live, .keyReachesFrontApp:
            if facts.isSecureInputEnabled, trigger.route == .eventTap {
                self = trigger.waitsForKeyDown ? .secureInputStopsShortcut : .secureInputHidesOtherKeys
            } else if health == .keyReachesFrontApp {
                self = .keyReachesFrontApp
            } else if let notice = facts.globeKeyAction.flatMap({ Self(globeKeyAction: $0, trigger: trigger) }) {
                self = notice
            } else {
                return nil
            }
        }
    }

    private init?(globeKeyAction: GlobeKeyAction, trigger: ShortcutTrigger) {
        let pressesFn = trigger == .chord(SingleKey.function.chord)
        let pressesFnTwice = trigger == .doubleTap(.function)
        switch globeKeyAction {
        case .changeInputSource where pressesFn || pressesFnTwice: self = .fnChangesInputSource
        case .showEmojiAndSymbols where pressesFn || pressesFnTwice: self = .fnShowsEmoji
        case .startDictation where pressesFnTwice: self = .fnStartsDictation
        default: return nil
        }
    }
}

private extension ShortcutTrigger {
    var waitsForKeyDown: Bool {
        switch self {
        case let .chord(chord): chord.key != nil
        case .doubleTap(.key): true
        case .doubleTap(.modifier), .doubleTap(.function): false
        }
    }
}
