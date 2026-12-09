import Carbon.HIToolbox
import Foundation
@testable import Shared
@testable import ShortcutClient
import Testing

struct ShortcutConflictAgreementTests {
    @Test
    func `each trigger of a pair the rule allows can be performed without pressing the other, and no way of performing it runs the other to its release`() {
        var random = SplitMix64(state: 2027)
        var allowed = 0
        for _ in 0 ..< 20000 {
            let triggers = TriggerPick.pair(using: &random)
            guard !triggers[.dictate]!.conflicts(with: triggers[.pasteLast]!) else { continue }
            allowed += 1
            for performer in TriggerPick.pairActions {
                let other = performer.other
                let avoiding = Gesture(performing: triggers[performer]!, .avoiding(triggers[other]!), using: &random)
                guard !avoiding.play(onEngineServing: triggers).presses(other) else {
                    Issue.record("\(avoiding) for \(performer) on \(triggers[performer]!) presses \(triggers[other]!)")
                    return
                }
                for _ in 0 ..< 3 {
                    let anyWay = Gesture(performing: triggers[performer]!, .anySideWithOrWithoutFn, using: &random)
                    guard !anyWay.play(onEngineServing: triggers).releases(other) else {
                        Issue.record("\(anyWay) for \(performer) on \(triggers[performer]!) runs \(triggers[other]!) to its release")
                        return
                    }
                }
            }
        }
        #expect(allowed > 15000)
    }

    @Test
    func `a keyed trigger refused beside a keyless chord presses that chord whenever its modifiers lead by more than the settle window`() {
        var random = SplitMix64(state: 2028)
        var refused = 0
        for _ in 0 ..< 20000 {
            let triggers = TriggerPick.pair(using: &random)
            guard case let .chord(dictation) = triggers[.dictate]!, dictation.key == nil,
                  triggers[.dictate]!.conflicts(with: triggers[.pasteLast]!)
            else { continue }
            refused += 1
            let dictationFirst = Gesture(performing: triggers[.pasteLast]!, .holdingFirst(dictation.modifiers), using: &random)
            guard dictationFirst.play(onEngineServing: triggers).presses(.dictate) else {
                Issue.record("\(dictationFirst) for paste on \(triggers[.pasteLast]!) does not press \(triggers[.dictate]!)")
                return
            }
        }
        #expect(refused > 500)
    }
}

private extension ShortcutAction {
    var other: Self { self == .dictate ? .pasteLast : .dictate }
}

private extension [ShortcutMatcher.Event] {
    func presses(_ action: ShortcutAction) -> Bool {
        contains { if case .pressed(action, _) = $0 { true } else { false } }
    }

    func releases(_ action: ShortcutAction) -> Bool {
        contains { if case .released(action, _) = $0 { true } else { false } }
    }
}

private struct TriggerPick {
    static let keys = [kVK_ANSI_A, kVK_ANSI_V, kVK_Space, kVK_F5, kVK_F13, kVK_LeftArrow].map { KeyCode(rawValue: UInt16($0))! }
    static let sides: [ModifierSide] = [.either, .left, .right]

    var trigger: ShortcutTrigger

    static let pairActions: [ShortcutAction] = [.dictate, .pasteLast]

    static func pair(using random: inout SplitMix64) -> [ShortcutAction: ShortcutTrigger] {
        Dictionary(uniqueKeysWithValues: pairActions.map { ($0, TriggerPick(for: $0, using: &random).trigger) })
    }

    init(for action: ShortcutAction, using random: inout SplitMix64) {
        repeat {
            trigger = Self.any(using: &random)
        } while action.refusal(of: trigger) != nil
    }

    private static func any(using random: inout SplitMix64) -> ShortcutTrigger {
        switch Int.random(in: 0 ..< 10, using: &random) {
        case 0 ..< 5:
            let modifiers = modifiers(count: Int.random(in: 0 ... 2, using: &random), using: &random)
            return .chord(KeyChord(modifiers: modifiers, key: keys.randomElement(using: &random)!))
        case 5 ..< 7:
            let modifiers = modifiers(count: Int.random(in: 0 ... 3, using: &random), using: &random)
            return .chord(KeyChord(modifiers: modifiers, key: nil) ?? SingleKey.function.chord)
        default:
            switch Int.random(in: 0 ..< 3, using: &random) {
            case 0: return .doubleTap(.key(keys.randomElement(using: &random)!))
            case 1: return .doubleTap(.function)
            default: return .doubleTap(.modifier(SidedModifier.allCases.randomElement(using: &random)!, sides.randomElement(using: &random)!))
            }
        }
    }

    private static func modifiers(count: Int, using random: inout SplitMix64) -> ModifierSet {
        var modifiers = ModifierSet(function: Int.random(in: 0 ..< 4, using: &random) == 0)
        for group in SidedModifier.allCases.shuffled(using: &random).prefix(count) {
            modifiers[group] = sides.randomElement(using: &random)!
        }
        return modifiers
    }
}

private struct Gesture: CustomStringConvertible {
    enum Action {
        case press(ModifierKey)
        case release(ModifierKey)
        case keyDown(KeyCode)
        case keyRepeat(KeyCode)
        case keyUp(KeyCode)
    }

    enum Way {
        case anySideWithOrWithoutFn
        case avoiding(ShortcutTrigger)
        case holdingFirst(ModifierSet)
    }

    static let pauses: [TimeInterval] = [0.01, 0.05, 0.1, 0.2, 0.5]
    static let pastTheSettleWindow: [TimeInterval] = [0.2, 0.5, 1.2]
    static let functionRow = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]

    var steps: [(time: TimeInterval, action: Action)] = []

    var description: String { steps.map { "\($0.time) \($0.action)" }.joined(separator: ", ") }

    init(performing trigger: ShortcutTrigger, _ way: Way, using random: inout SplitMix64) {
        var time = 0.0
        func step(_ action: Action, after pauses: [TimeInterval] = Self.pauses) {
            time += pauses.randomElement(using: &random)!
            steps.append((time, action))
        }
        let press = trigger.onePress
        var first: [ModifierKey] = []
        var rest: [ModifierKey] = []
        for group in SidedModifier.allCases {
            guard let side = press.modifiers[group] else { continue }
            let pressed = side == .either ? Self.side(for: group, way, using: &random) : side
            let key = ModifierKey.of(group, pressed)
            if case let .holdingFirst(needed) = way, needed[group] != nil { first.append(key) } else { rest.append(key) }
        }
        if press.modifiers.function || Self.holdsFnTheChordDrops(from: press.key, way, using: &random) {
            if case let .holdingFirst(needed) = way, needed.function { first.append(.function) } else { rest.append(.function) }
        }
        first.shuffle(using: &random)
        rest.shuffle(using: &random)
        let lead: [TimeInterval] = if case .holdingFirst = way { Self.pastTheSettleWindow } else { Self.pauses }
        func pressModifiers() {
            for modifier in first { step(.press(modifier)) }
            for (index, modifier) in rest.enumerated() { step(.press(modifier), after: index == 0 ? lead : Self.pauses) }
        }
        let modifiers = first + rest
        switch trigger {
        case let .chord(chord):
            pressModifiers()
            if let key = chord.key {
                step(.keyDown(key), after: rest.isEmpty ? lead : Self.pauses)
                if Bool.random(using: &random) { step(.keyRepeat(key), after: [0.5]) }
                step(.keyUp(key))
            }
            for modifier in modifiers.shuffled(using: &random) { step(.release(modifier)) }
        case let .doubleTap(.key(key)):
            pressModifiers()
            for tap in 0 ..< 2 {
                step(.keyDown(key), after: tap == 0 && rest.isEmpty ? lead : [0.05, 0.2, 0.35])
                step(.keyUp(key), after: [0.02, 0.1])
            }
            for modifier in modifiers { step(.release(modifier)) }
        case .doubleTap:
            for _ in 0 ..< 2 {
                step(.press(modifiers[0]), after: [0.05, 0.2, 0.35])
                step(.release(modifiers[0]), after: [0.02, 0.1])
            }
        }
    }

    private static func side(for group: SidedModifier, _ way: Way, using random: inout SplitMix64) -> ModifierSide {
        let named: ModifierSide? = switch way {
        case .anySideWithOrWithoutFn: nil
        case let .avoiding(other): other.onePress.key == nil ? other.onePress.modifiers[group].map(\.opposite) : nil
        case let .holdingFirst(needed): needed[group]
        }
        if let named, named != .either { return named }
        return Bool.random(using: &random) ? .left : .right
    }

    private static func holdsFnTheChordDrops(from key: KeyCode?, _ way: Way, using random: inout SplitMix64) -> Bool {
        guard let key, key.isFnFlagged else { return false }
        switch way {
        case .anySideWithOrWithoutFn: return Bool.random(using: &random)
        case .avoiding: return functionRow.contains(Int(key.rawValue))
        case let .holdingFirst(needed): return needed.function || Bool.random(using: &random)
        }
    }

    func play(onEngineServing triggers: [ShortcutAction: ShortcutTrigger]) -> [ShortcutMatcher.Event] {
        var matcher = ShortcutMatcher()
        var keyboard = ShortcutKeyboard()
        var hotKeysDown: Set<ShortcutAction> = []
        var events = matcher.setTriggers(triggers.filter { $0.value.route == .eventTap })
        for (time, action) in steps {
            let event = switch action {
            case let .press(modifier): keyboard.press(modifier, at: time)
            case let .release(modifier): keyboard.release(modifier, at: time)
            case let .keyDown(key): keyboard.press(key, at: time)
            case let .keyRepeat(key): keyboard.autoRepeat(key, at: time)
            case let .keyUp(key): keyboard.release(key, at: time)
            }
            events += matcher.handle(event).events
            for (served, trigger) in triggers {
                guard case let .hotKey(keyCode, carbonModifiers) = trigger.route else { continue }
                switch event.kind {
                case let .keyDown(key, isRepeat: false) where Int(key.rawValue) == keyCode && keyboard.carbonModifiers == carbonModifiers:
                    hotKeysDown.insert(served)
                    events.append(.pressed(served, at: time))
                case let .keyUp(key) where Int(key.rawValue) == keyCode:
                    if hotKeysDown.remove(served) != nil { events.append(.released(served, at: time)) }
                default:
                    break
                }
            }
        }
        return events + matcher.advance(to: (steps.last?.time ?? 0) + 5)
    }
}

private extension ModifierKey {
    static func of(_ group: SidedModifier, _ side: ModifierSide) -> Self {
        switch (group, side) {
        case (.control, .right): .rightControl
        case (.control, _): .leftControl
        case (.option, .right): .rightOption
        case (.option, _): .leftOption
        case (.shift, .right): .rightShift
        case (.shift, _): .leftShift
        case (.command, .right): .rightCommand
        case (.command, _): .leftCommand
        }
    }
}

private extension ModifierSide {
    var opposite: Self {
        switch self {
        case .left: .right
        case .right: .left
        case .either: .either
        }
    }
}

private extension ShortcutKeyboard {
    var carbonModifiers: Int {
        let held = held
        return [(held.control, controlKey), (held.option, optionKey), (held.shift, shiftKey), (held.command, cmdKey)]
            .reduce(0) { flags, group in group.0.isEmpty ? flags : flags | group.1 }
    }
}
