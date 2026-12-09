import Carbon.HIToolbox
@testable import Shared
import Testing

struct ShortcutActionTests {
    @Test(arguments: [
        chord(ModifierSet(option: .either), kVK_Space),
        chord(ModifierSet(option: .either, shift: .either), kVK_Space),
        chord(ModifierSet(option: .right), kVK_Space),
        chord(ModifierSet(function: true), kVK_ANSI_A),
        chord(ModifierSet(command: .either), kVK_ANSI_C),
        chord(ModifierSet(control: .either), kVK_LeftArrow),
        chord(ModifierSet(), kVK_F1),
        chord(ModifierSet(), kVK_F13),
        chord(ModifierSet(), kVK_F20),
        chord(ModifierSet(shift: .either), kVK_F13),
        chord(ModifierSet(), kVK_ANSI_Keypad5),
        chord(ModifierSet(), kVK_ANSI_KeypadEnter),
        chord(ModifierSet(), kVK_ANSI_KeypadClear),
        chord(ModifierSet(), kVK_Home),
        chord(ModifierSet(), kVK_End),
        chord(ModifierSet(), kVK_PageUp),
        chord(ModifierSet(), kVK_PageDown),
        chord(ModifierSet(), kVK_ForwardDelete),
        chord(ModifierSet(), kVK_Help),
        .doubleTap(.key(key(kVK_F13))),
        .doubleTap(.key(key(kVK_Home))),
    ])
    func `each action accepts a chord with a modifier, a key that may stand alone, and that key pressed twice`(trigger: ShortcutTrigger) {
        for action in ShortcutAction.allCases {
            #expect(action.refusal(of: trigger) == nil, "\(action)")
        }
    }

    @Test(arguments: [
        chord(ModifierSet(function: true)),
        chord(ModifierSet(command: .right)),
        chord(ModifierSet(shift: .left)),
        chord(ModifierSet(control: .either, option: .either)),
        .doubleTap(.function),
        .doubleTap(.modifier(.command, .either)),
        .doubleTap(.modifier(.shift, .right)),
    ])
    func `dictation accepts a press without a key, and paste and cancel refuse it because each needs a key`(trigger: ShortcutTrigger) {
        #expect(ShortcutAction.dictate.refusal(of: trigger) == nil)
        #expect(ShortcutAction.pasteLast.refusal(of: trigger) == .needsKey)
        #expect(ShortcutAction.cancel.refusal(of: trigger) == .needsKey)
    }

    @Test(arguments: [
        chord(ModifierSet(), kVK_ANSI_A),
        chord(ModifierSet(), kVK_ANSI_1),
        chord(ModifierSet(), kVK_ANSI_Period),
        chord(ModifierSet(), kVK_Space),
        chord(ModifierSet(), kVK_Return),
        chord(ModifierSet(), kVK_Tab),
        chord(ModifierSet(), kVK_Delete),
        chord(ModifierSet(), kVK_LeftArrow),
        chord(ModifierSet(), kVK_UpArrow),
        chord(ModifierSet(shift: .either), kVK_ANSI_A),
        chord(ModifierSet(shift: .right), kVK_Space),
        chord(ModifierSet(shift: .either), kVK_LeftArrow),
    ])
    func `each action refuses one press of a typing or editing key, alone or with Shift, because it needs a modifier`(trigger: ShortcutTrigger) {
        for action in ShortcutAction.allCases {
            #expect(action.refusal(of: trigger) == .needsModifier, "\(action)")
        }
    }

    @Test(arguments: [kVK_ANSI_A, kVK_ANSI_1, kVK_Space, kVK_Return, kVK_Delete, kVK_LeftArrow])
    func `dictation accepts a typing or editing key pressed twice, and paste and cancel refuse it because each needs a modifier`(keyCode: Int) {
        let trigger = ShortcutTrigger.doubleTap(.key(key(keyCode)))

        #expect(ShortcutAction.dictate.refusal(of: trigger) == nil)
        #expect(ShortcutAction.pasteLast.refusal(of: trigger) == .needsModifier)
        #expect(ShortcutAction.cancel.refusal(of: trigger) == .needsModifier)
    }

    @Test
    func `cancel takes Escape alone, pressed once, and dictation and paste need a modifier with it`() {
        #expect(ShortcutAction.cancel.refusal(of: .escape) == nil)
        #expect(ShortcutAction.dictate.refusal(of: .escape) == .needsModifier)
        #expect(ShortcutAction.pasteLast.refusal(of: .escape) == .needsModifier)
    }

    @Test(arguments: [chord(ModifierSet(shift: .either), kVK_Escape), .doubleTap(.key(key(kVK_Escape)))])
    func `cancel refuses Escape with Shift or twice, because Petal uses it during a recording, and paste wants a modifier`(trigger: ShortcutTrigger) {
        #expect(ShortcutAction.cancel.refusal(of: trigger) == .usedDuringRecording)
        #expect(ShortcutAction.pasteLast.refusal(of: trigger) == .needsModifier)
    }

    @Test(arguments: [
        chord(ModifierSet(control: .either), kVK_Escape),
        chord(ModifierSet(option: .right), kVK_Escape),
        chord(ModifierSet(shift: .either, command: .either), kVK_Escape),
        chord(ModifierSet(function: true), kVK_Escape),
        chord(ModifierSet(control: .either), kVK_ANSI_X),
        chord(ModifierSet(control: .left, shift: .either), kVK_ANSI_X),
        chord(ModifierSet(control: .either, function: true), kVK_ANSI_X),
        chord(ModifierSet(control: .either), kVK_ANSI_S),
        chord(ModifierSet(control: .right, shift: .either), kVK_ANSI_S),
    ])
    func `cancel refuses Escape with a modifier, and Control-X and Control-S of Send Now, because Petal uses them during a recording, and the other actions accept them`(
        trigger: ShortcutTrigger
    ) {
        #expect(ShortcutAction.cancel.refusal(of: trigger) == .usedDuringRecording)
        #expect(ShortcutAction.dictate.refusal(of: trigger) == nil)
        #expect(ShortcutAction.pasteLast.refusal(of: trigger) == nil)
    }

    @Test(arguments: [
        chord(ModifierSet(control: .either, option: .either), kVK_ANSI_X),
        chord(ModifierSet(control: .either, command: .either), kVK_ANSI_X),
        chord(ModifierSet(option: .either), kVK_ANSI_X),
        chord(ModifierSet(control: .either, command: .either), kVK_ANSI_S),
        chord(ModifierSet(command: .either), kVK_ANSI_S),
    ])
    func `cancel accepts X and S with Option or Command, which Send Now does not take`(trigger: ShortcutTrigger) {
        #expect(ShortcutAction.cancel.refusal(of: trigger) == nil)
    }

    @Test(arguments: ShortcutAction.allCases)
    func `of every key code, only the function keys, the keypad keys, six navigation keys and Escape for cancel can be pressed alone`(action: ShortcutAction) {
        let alone = (UInt16.min...UInt16.max).compactMap(KeyCode.init(rawValue:)).filter {
            action.refusal(of: .chord(KeyChord(modifiers: ModifierSet(), key: $0))) == nil
        }

        #expect(Set(alone.map { Int($0.rawValue) }) == keysThatStandAlone.union(action == .cancel ? [kVK_Escape] : []))
    }

    @Test
    func `of every key code pressed twice, paste and cancel take only the keys that can be pressed alone, and dictation takes each`() {
        let keys = (UInt16.min...UInt16.max).compactMap(KeyCode.init(rawValue:))

        for action in [ShortcutAction.pasteLast, .cancel] {
            let takes = keys.filter { action.refusal(of: .doubleTap(.key($0))) == nil }
            #expect(Set(takes.map { Int($0.rawValue) }) == keysThatStandAlone, "\(action)")
        }
        #expect(keys.allSatisfy { ShortcutAction.dictate.refusal(of: .doubleTap(.key($0))) == nil })
    }
}

private let keysThatStandAlone: Set<Int> = [
    kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
    kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
    kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
    kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus, kVK_ANSI_KeypadClear,
    kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadEnter, kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadEquals, kVK_JIS_KeypadComma,
    kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
]

private func chord(_ modifiers: ModifierSet, _ keyCode: Int? = nil) -> ShortcutTrigger {
    .chord(KeyChord(modifiers: modifiers, key: keyCode.map(key))!)
}

private func key(_ code: Int) -> KeyCode {
    KeyCode(rawValue: UInt16(code))!
}
