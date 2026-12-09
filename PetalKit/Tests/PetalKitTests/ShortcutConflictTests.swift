import Carbon.HIToolbox
@testable import Shared
import Testing

struct ShortcutConflictTests {
    @Test(arguments: [
        (chord(ModifierSet(option: .either), kVK_Space), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(option: .either), kVK_Space), chord(ModifierSet(option: .right), kVK_Space)),
        (chord(ModifierSet(option: .left), kVK_Space), chord(ModifierSet(option: .left), kVK_Space)),
        (chord(ModifierSet(shift: .either, command: .either), kVK_ANSI_V), chord(ModifierSet(shift: .right, command: .right), kVK_ANSI_V)),
        (chord(ModifierSet(option: .either), kVK_Space), chord(ModifierSet(option: .either, function: true), kVK_Space)),
        (chord(ModifierSet(option: .right, function: true), kVK_Space), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(), kVK_F13), .doubleTap(.key(key(kVK_F13)))),
        (chord(ModifierSet(function: true), kVK_F13), .doubleTap(.key(key(kVK_F13)))),
        (.doubleTap(.key(key(kVK_F13))), .doubleTap(.key(key(kVK_F13)))),
    ])
    func `two triggers with a key conflict on the same key when each modifier is in both, on sides one key can be, or in neither, whatever fn does`(
        one: ShortcutTrigger,
        other: ShortcutTrigger
    ) {
        #expect(one.conflicts(with: other))
        #expect(other.conflicts(with: one))
    }

    @Test(arguments: [
        (chord(ModifierSet(option: .left), kVK_Space), chord(ModifierSet(option: .right), kVK_Space)),
        (chord(ModifierSet(command: .left), kVK_ANSI_V), chord(ModifierSet(command: .right), kVK_ANSI_V)),
        (chord(ModifierSet(option: .either, shift: .either), kVK_Space), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(option: .right, command: .left), kVK_Space), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(option: .either), kVK_ANSI_V), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(command: .either), kVK_F13), .doubleTap(.key(key(kVK_F13)))),
        (.doubleTap(.key(key(kVK_F14))), chord(ModifierSet(), kVK_F13)),
        (.doubleTap(.key(key(kVK_ANSI_A))), chord(ModifierSet(command: .either), kVK_ANSI_A)),
    ])
    func `two triggers with a key do not conflict on another key, a modifier in one only, or the two sides of a modifier`(
        one: ShortcutTrigger,
        other: ShortcutTrigger
    ) {
        #expect(!one.conflicts(with: other))
        #expect(!other.conflicts(with: one))
    }

    @Test(arguments: [
        (chord(ModifierSet(option: .either)), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(option: .either)), chord(ModifierSet(option: .right), kVK_Space)),
        (chord(ModifierSet(option: .right)), chord(ModifierSet(option: .right), kVK_Space)),
        (chord(ModifierSet(command: .either)), chord(ModifierSet(shift: .either, command: .either), kVK_ANSI_V)),
        (chord(ModifierSet(command: .right)), chord(ModifierSet(shift: .left, command: .right), kVK_ANSI_V)),
        (chord(ModifierSet(command: .either)), chord(ModifierSet(command: .either, function: true), kVK_ANSI_V)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(function: true), kVK_Space)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_F5)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_F12)),
        (chord(ModifierSet(function: true)), .doubleTap(.key(key(kVK_F1)))),
        (chord(ModifierSet(control: .either, function: true)), chord(ModifierSet(control: .either), kVK_F5)),
        (.doubleTap(.function), chord(ModifierSet(control: .right, function: true))),
        (chord(ModifierSet(command: .either)), .doubleTap(.modifier(.command, .right))),
        (.doubleTap(.function), .doubleTap(.function)),
    ])
    func `a trigger without a key conflicts with every trigger whose every press holds its modifiers, on its side if it names one, and fn if it needs fn`(
        keyless: ShortcutTrigger,
        other: ShortcutTrigger
    ) {
        #expect(keyless.conflicts(with: other))
        #expect(other.conflicts(with: keyless))
    }

    @Test(arguments: [
        (ShortcutTrigger.doubleTap(.modifier(.option, .either)), chord(ModifierSet(option: .either), kVK_ANSI_V)),
        (.doubleTap(.modifier(.command, .right)), chord(ModifierSet(command: .right), kVK_ANSI_V)),
        (.doubleTap(.function), chord(ModifierSet(function: true), kVK_Space)),
        (.doubleTap(.function), chord(ModifierSet(), kVK_F5)),
        (.doubleTap(.function), .doubleTap(.key(key(kVK_F5)))),
    ])
    func `a double-tap of a modifier does not conflict with a trigger that has a key, whatever that press holds`(
        doubleTap: ShortcutTrigger,
        keyed: ShortcutTrigger
    ) {
        #expect(!doubleTap.conflicts(with: keyed))
        #expect(!keyed.conflicts(with: doubleTap))
    }

    @Test(arguments: [
        (chord(ModifierSet(command: .right)), chord(ModifierSet(shift: .either, command: .either), kVK_ANSI_V)),
        (chord(ModifierSet(option: .right)), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(option: .right)), chord(ModifierSet(option: .left), kVK_Space)),
        (.doubleTap(.modifier(.command, .right)), chord(ModifierSet(command: .either), kVK_ANSI_V)),
        (chord(ModifierSet(command: .right)), chord(ModifierSet(command: .left))),
        (chord(ModifierSet(command: .right)), chord(ModifierSet(shift: .left, command: .left))),
        (chord(ModifierSet(command: .left)), .doubleTap(.modifier(.command, .right))),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_F13)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_F20)),
        (chord(ModifierSet(function: true)), .doubleTap(.key(key(kVK_F13)))),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_LeftArrow)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(), kVK_Home)),
        (chord(ModifierSet(control: .either, function: true)), chord(ModifierSet(control: .either), kVK_Home)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(option: .either), kVK_Space)),
        (chord(ModifierSet(function: true)), chord(ModifierSet(command: .either), kVK_ANSI_V)),
        (chord(ModifierSet(command: .either, function: true)), chord(ModifierSet(command: .either), kVK_ANSI_V)),
        (chord(ModifierSet(option: .either, shift: .either)), chord(ModifierSet(option: .either), kVK_ANSI_V)),
        (chord(ModifierSet(option: .either, shift: .either)), chord(ModifierSet(control: .either, option: .either))),
        (.doubleTap(.function), .doubleTap(.modifier(.command, .either))),
        (.doubleTap(.modifier(.shift, .either)), chord(ModifierSet(control: .either), kVK_Space)),
    ])
    func `a trigger without a key does not conflict with a press that lacks one of its modifiers, may hold it on the other side, or holds fn only on some keyboards`(
        keyless: ShortcutTrigger,
        other: ShortcutTrigger
    ) {
        #expect(!keyless.conflicts(with: other))
        #expect(!other.conflicts(with: keyless))
    }
}

private func chord(_ modifiers: ModifierSet, _ keyCode: Int? = nil) -> ShortcutTrigger {
    .chord(KeyChord(modifiers: modifiers, key: keyCode.map(key))!)
}

private func key(_ code: Int) -> KeyCode {
    KeyCode(rawValue: UInt16(code))!
}
