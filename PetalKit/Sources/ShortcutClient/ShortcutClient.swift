import Carbon.HIToolbox
import CoreGraphics
import Dependencies
import DependenciesMacros
import Foundation
import Shared

@DependencyClient
public struct ShortcutClient: Sendable {
    /// One stream for the life of the app. A second call replaces the first stream.
    public var events: @MainActor @Sendable () -> AsyncStream<ShortcutEvent> = { .finished }
    /// Makes the served shortcuts equal to `triggers`. Safe to call again with the same value, and retries anything that is not live.
    public var serve: @MainActor @Sendable (_ triggers: [ShortcutAction: ShortcutTrigger], _ accessibilityGranted: Bool) -> Void = { _, _ in }
    /// Whether each served trigger works. An action is missing until the event tap has answered for its trigger.
    public var health: @MainActor @Sendable () -> [ShortcutAction: ShortcutHealth] = { [:] }
    /// The keys down on the keyboard now, modifiers apart, whichever app gets their events.
    public var keysDown: @Sendable () -> Set<KeyCode> = { [] }
    /// While a password field or Secure Keyboard Entry is active, an event tap sees modifier changes and no key-downs.
    public var isSecureInputEnabled: @Sendable () -> Bool = { false }
    public var globeKeyAction: @Sendable () -> GlobeKeyAction? = { nil }
}

/// For each action, every `pressed` is followed by exactly one `released` or one `abandoned` before the next `pressed`.
public enum ShortcutEvent: Equatable, Sendable {
    case pressed(ShortcutAction, at: Date)
    case released(ShortcutAction, at: Date)
    /// The press ended with no release. It became part of a chord, or its trigger is no longer served.
    case abandoned(ShortcutAction)
}

public enum ShortcutHealth: Equatable, Sendable {
    case live
    case needsPermission
    /// An event tap can drop the key of a chord only with Accessibility. With Input Monitoring alone it only listens.
    case keyReachesFrontApp
    case notListening
    case hotKeyRefused
}

/// `AppleFnUsageType` in `com.apple.HIToolbox`, which "Press 🌐︎ key to" in System Settings > Keyboard sets.
public enum GlobeKeyAction: Int, Sendable {
    case nothing = 0
    case changeInputSource = 1
    case showEmojiAndSymbols = 2
    case startDictation = 3
}

extension ShortcutClient: DependencyKey {
    public static var liveValue: Self {
        Self(
            events: { LiveShortcutEngine.shared.events() },
            serve: { LiveShortcutEngine.shared.serve($0, accessibilityGranted: $1) },
            health: { LiveShortcutEngine.shared.health() },
            keysDown: { KeyCode.down { CGEventSource.keyState(.hidSystemState, key: $0) } },
            isSecureInputEnabled: { IsSecureEventInputEnabled() },
            globeKeyAction: {
                let value = CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString)
                return (value as? Int).flatMap(GlobeKeyAction.init)
            }
        )
    }
}

extension ShortcutClient: TestDependencyKey {
    public static var testValue: Self {
        Self(
            events: { .finished },
            serve: { _, _ in },
            health: { [:] },
            keysDown: { [] },
            isSecureInputEnabled: { false },
            globeKeyAction: { nil }
        )
    }
}

extension KeyCode {
    static func down(where isDown: (CGKeyCode) -> Bool) -> Set<KeyCode> {
        Set(all.filter { isDown($0.rawValue) })
    }

    private static let all = (0 ... 255).compactMap(KeyCode.init(rawValue:))
}

public extension DependencyValues {
    var shortcutClient: ShortcutClient {
        get { self[ShortcutClient.self] }
        set { self[ShortcutClient.self] = newValue }
    }
}
