import Carbon.HIToolbox
import Shared
import Testing

struct ShortcutSettingsTests {
    @Test
    func `an action refuses a trigger for its own reason before it looks at the other shortcuts`() {
        let settings = ShortcutSettings(dictate: .on(optionSpace))

        #expect(settings.refusal(of: optionAlone, for: .pasteLast) == .needsKey)
        #expect(settings.refusal(of: spaceAlone, for: .pasteLast) == .needsModifier)
        #expect(settings.refusal(of: spaceAlone, for: .dictate) == .needsModifier)
    }

    @Test(arguments: [
        (ShortcutSettings(dictate: .on(optionSpace)), optionSpace, ShortcutAction.pasteLast, ShortcutAction.dictate),
        (ShortcutSettings(dictate: .on(optionAlone)), optionSpace, .pasteLast, .dictate),
        (ShortcutSettings(dictate: .on(fnAlone)), f5, .pasteLast, .dictate),
        (ShortcutSettings(pasteLast: .on(optionSpace)), optionSpace, .dictate, .pasteLast),
        (ShortcutSettings(pasteLast: .on(optionSpace)), optionAlone, .dictate, .pasteLast),
        (ShortcutSettings(pasteLast: .on(f5)), fnAlone, .dictate, .pasteLast),
    ])
    func `each action refuses a trigger that one gesture fires with the shortcut of the other`(
        settings: ShortcutSettings,
        trigger: ShortcutTrigger,
        action: ShortcutAction,
        other: ShortcutAction
    ) {
        #expect(settings.refusal(of: trigger, for: action) == .alsoFires(other))
    }

    @Test(arguments: [
        (ShortcutSettings(dictate: .on(optionSpace)), commandShiftV, ShortcutAction.pasteLast),
        (ShortcutSettings(dictate: .on(fnAlone)), commandShiftV, .pasteLast),
        (ShortcutSettings(dictate: .on(rightOptionAlone)), leftOptionSpace, .pasteLast),
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(commandShiftV)), optionSpace, .dictate),
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(commandShiftV)), commandShiftV, .pasteLast),
        (ShortcutSettings(pasteLast: .on(commandShiftV)), fnAlone, .dictate),
        (ShortcutSettings(dictate: .on(rightCommandAlone)), commandShiftV, .pasteLast),
        (ShortcutSettings(pasteLast: .on(commandShiftV)), rightCommandAlone, .dictate),
        (ShortcutSettings(dictate: .on(fnAlone)), f13, .pasteLast),
        (ShortcutSettings(pasteLast: .on(f13)), fnAlone, .dictate),
    ])
    func `an action takes a trigger that the rule lets beside the other one, or its own stored one`(
        settings: ShortcutSettings,
        trigger: ShortcutTrigger,
        action: ShortcutAction
    ) {
        #expect(settings.refusal(of: trigger, for: action) == nil)
    }

    @Test(arguments: [
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(optionSpace)), optionSpace),
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(optionSpace)), rightOptionSpace),
        (ShortcutSettings(pasteLast: .on(optionAlone)), optionSpace),
        (ShortcutSettings(pasteLast: .on(.doubleTap(.key(space)))), .doubleTap(.key(space))),
    ])
    func `a stored trigger that is not served, because it gives way or its action refuses it, blocks no other action`(
        settings: ShortcutSettings,
        trigger: ShortcutTrigger
    ) {
        #expect(settings.served[.pasteLast] == nil)
        #expect(settings.refusal(of: trigger, for: .dictate) == nil)
    }

    @Test
    func `the engine serves the trigger of every action that has one`() {
        let settings = ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(commandShiftV))

        #expect(settings.served == [.dictate: fnAlone, .pasteLast: commandShiftV])
        #expect(settings.service(of: .dictate) == .served(fnAlone))
        #expect(settings.service(of: .pasteLast) == .served(commandShiftV))
    }

    @Test(arguments: [
        (optionSpace, optionSpace),
        (optionAlone, optionSpace),
        (fnAlone, f5),
        (.doubleTap(.key(KeyCode(rawValue: UInt16(kVK_F5))!)), f5),
    ])
    func `of two stored triggers that one gesture fires together, the engine serves only dictation's`(dictation: ShortcutTrigger, paste: ShortcutTrigger) {
        let settings = ShortcutSettings(dictate: .on(dictation), pasteLast: .on(paste))

        #expect(settings.served == [.dictate: dictation])
        #expect(settings.service(of: .dictate) == .served(dictation))
        #expect(settings.service(of: .pasteLast) == .yields(paste, to: .dictate))
    }

    @Test
    func `an action whose setting is off is off`() {
        for action in ShortcutAction.allCases {
            #expect(ShortcutSettings().service(of: action) == .off, "\(action)")
        }
        #expect(ShortcutSettings().served == [:])
    }

    @Test
    func `a stored trigger that its action refuses is off, and the trigger of the other action is served`() {
        let refusedByHand = ShortcutSettings(dictate: .on(spaceAlone), pasteLast: .on(optionAlone))
        #expect(refusedByHand.served == [:])
        #expect(refusedByHand.service(of: .dictate) == .off)
        #expect(refusedByHand.service(of: .pasteLast) == .off)

        let pasteBesideRefusedDictation = ShortcutSettings(dictate: .on(spaceAlone), pasteLast: .on(fnSpace))
        #expect(pasteBesideRefusedDictation.served == [.pasteLast: fnSpace])
        #expect(pasteBesideRefusedDictation.service(of: .pasteLast) == .served(fnSpace))

        let pasteAlone = ShortcutSettings(pasteLast: .on(optionSpace))
        #expect(pasteAlone.served == [.pasteLast: optionSpace])
        #expect(pasteAlone.service(of: .dictate) == .off)
    }

    @Test
    func `each action reads and writes its own setting`() {
        var settings = ShortcutSettings()
        settings[.pasteLast] = .on(commandShiftV)
        settings[.dictate] = .on(fnAlone)

        #expect(settings == ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(commandShiftV)))
        #expect(settings[.dictate] == .on(fnAlone))
        #expect(settings[.pasteLast] == .on(commandShiftV))
    }
}

private let space = KeyCode(rawValue: UInt16(kVK_Space))!
private let spaceAlone = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(), key: space))
private let optionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: space))
private let fnSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(function: true), key: space))
private let leftOptionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .left), key: space))
private let rightOptionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .right), key: space))
private let optionAlone = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: nil)!)
private let rightOptionAlone = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .right), key: nil)!)
private let rightCommandAlone = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(command: .right), key: nil)!)
private let fnAlone = ShortcutTrigger.chord(SingleKey.function.chord)
private let f5 = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(), key: KeyCode(rawValue: UInt16(kVK_F5))!))
private let f13 = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(), key: KeyCode(rawValue: UInt16(kVK_F13))!))
private let commandShiftV = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(shift: .either, command: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_V))!))
