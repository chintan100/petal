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
        (ShortcutSettings(cancel: .on(optionSpace)), optionSpace, .dictate, .cancel),
        (ShortcutSettings(cancel: .on(optionSpace)), optionAlone, .dictate, .cancel),
        (ShortcutSettings(cancel: .on(f5)), f5, .pasteLast, .cancel),
        (ShortcutSettings(dictate: .on(optionAlone)), optionSpace, .cancel, .dictate),
        (ShortcutSettings(pasteLast: .on(f5)), .doubleTap(.key(KeyCode(rawValue: UInt16(kVK_F5))!)), .cancel, .pasteLast),
    ])
    func `each action refuses a trigger that one gesture fires with the shortcut of another, though cancel's is served only while a recording runs`(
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
        (ShortcutSettings(cancel: .on(.escape)), optionSpace, .dictate),
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(commandShiftV)), .escape, .cancel),
        (ShortcutSettings(cancel: .on(commandPeriod)), optionEscape, .dictate),
        (ShortcutSettings(dictate: .on(optionEscape)), commandPeriod, .cancel),
    ])
    func `an action takes a trigger that the rule lets beside the other one, or its own stored one`(
        settings: ShortcutSettings,
        trigger: ShortcutTrigger,
        action: ShortcutAction
    ) {
        #expect(settings.refusal(of: trigger, for: action) == nil)
    }

    @Test(arguments: [
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(optionSpace)), optionSpace, ShortcutAction.dictate, ShortcutAction.pasteLast),
        (ShortcutSettings(dictate: .on(optionSpace), pasteLast: .on(optionSpace)), rightOptionSpace, .dictate, .pasteLast),
        (ShortcutSettings(pasteLast: .on(optionAlone)), optionSpace, .dictate, .pasteLast),
        (ShortcutSettings(pasteLast: .on(.doubleTap(.key(space)))), .doubleTap(.key(space)), .dictate, .pasteLast),
        (ShortcutSettings(dictate: .on(leftOptionSpace), cancel: .on(optionSpace)), rightOptionSpace, .pasteLast, .cancel),
        (ShortcutSettings(cancel: .on(controlX)), controlX, .dictate, .cancel),
        (ShortcutSettings(dictate: .on(optionEscape), cancel: .on(.escape)), controlEscape, .pasteLast, .cancel),
    ])
    func `a stored trigger that is not served, because it gives way or its action refuses it, blocks no other action`(
        settings: ShortcutSettings,
        trigger: ShortcutTrigger,
        action: ShortcutAction,
        stored: ShortcutAction
    ) {
        #expect(settings.served(whileRecording: true)[stored] == nil)
        #expect(settings.refusal(of: trigger, for: action) == nil)
    }

    @Test
    func `the engine serves the trigger of every action that has one`() {
        let settings = ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(commandShiftV))

        #expect(settings.served(whileRecording: false) == [.dictate: fnAlone, .pasteLast: commandShiftV])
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

        #expect(settings.served(whileRecording: false) == [.dictate: dictation])
        #expect(settings.service(of: .dictate) == .served(dictation))
        #expect(settings.service(of: .pasteLast) == .yields(paste, to: .dictate))
    }

    @Test
    func `cancel is served only while a recording runs, and the other actions either way`() {
        let settings = ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(commandShiftV), cancel: .on(commandPeriod))

        #expect(settings.served(whileRecording: false) == [.dictate: fnAlone, .pasteLast: commandShiftV])
        #expect(settings.served(whileRecording: true) == [.dictate: fnAlone, .pasteLast: commandShiftV, .cancel: commandPeriod])
        #expect(settings.service(of: .cancel) == .served(commandPeriod))
    }

    @Test(arguments: [
        (ShortcutSettings(dictate: .on(optionAlone), cancel: .on(optionSpace)), ShortcutAction.dictate),
        (ShortcutSettings(pasteLast: .on(f5), cancel: .on(f5)), .pasteLast),
    ])
    func `a stored cancel trigger that one gesture fires with another action's yields to it, even while a recording runs`(
        settings: ShortcutSettings,
        winner: ShortcutAction
    ) {
        #expect(settings.served(whileRecording: true)[.cancel] == nil)
        #expect(settings.served(whileRecording: true)[winner] == settings[winner].trigger)
        #expect(settings.service(of: .cancel) == .yields(settings.cancel.trigger!, to: winner))
    }

    @Test(arguments: [
        (ShortcutAction.dictate, optionEscape),
        (.dictate, fnEscape),
        (.dictate, commandShiftEscape),
        (.dictate, escapeTwice),
        (.pasteLast, optionEscape),
        (.pasteLast, controlEscape),
    ])
    func `the key monitor cancels on every Escape while cancel is on Escape, so cancel there and a trigger with Escape for another action refuse each other, and of the two stored, cancel gives way`(
        other: ShortcutAction,
        trigger: ShortcutTrigger
    ) {
        var besideOther = ShortcutSettings()
        besideOther[other] = .on(trigger)
        var both = besideOther
        both.cancel = .on(.escape)

        #expect(ShortcutSettings(cancel: .on(.escape)).refusal(of: trigger, for: other) == .alsoFires(.cancel))
        #expect(besideOther.refusal(of: .escape, for: .cancel) == .alsoFires(other))
        #expect(both.service(of: other) == .served(trigger))
        #expect(both.service(of: .cancel) == .yields(.escape, to: other))
        #expect(both.served(whileRecording: true) == [other: trigger])
    }

    @Test
    func `an action whose setting is off is off`() {
        for action in ShortcutAction.allCases {
            #expect(ShortcutSettings().service(of: action) == .off, "\(action)")
        }
        #expect(ShortcutSettings().served(whileRecording: true) == [:])
    }

    @Test
    func `a stored trigger that its action refuses is off, and the trigger of the other action is served`() {
        let refusedByHand = ShortcutSettings(dictate: .on(spaceAlone), pasteLast: .on(optionAlone))
        #expect(refusedByHand.served(whileRecording: false) == [:])
        #expect(refusedByHand.service(of: .dictate) == .off)
        #expect(refusedByHand.service(of: .pasteLast) == .off)

        let pasteBesideRefusedDictation = ShortcutSettings(dictate: .on(spaceAlone), pasteLast: .on(fnSpace))
        #expect(pasteBesideRefusedDictation.served(whileRecording: false) == [.pasteLast: fnSpace])
        #expect(pasteBesideRefusedDictation.service(of: .pasteLast) == .served(fnSpace))

        for refused in [escapeTwice, optionEscape, controlX, spaceAlone] {
            let cancelRefusedByHand = ShortcutSettings(cancel: .on(refused))
            #expect(cancelRefusedByHand.served(whileRecording: true) == [:], "\(refused)")
            #expect(cancelRefusedByHand.service(of: .cancel) == .off, "\(refused)")
        }

        let pasteAlone = ShortcutSettings(pasteLast: .on(optionSpace))
        #expect(pasteAlone.served(whileRecording: false) == [.pasteLast: optionSpace])
        #expect(pasteAlone.service(of: .dictate) == .off)
    }

    @Test
    func `each action reads and writes its own setting`() {
        var settings = ShortcutSettings()
        settings[.pasteLast] = .on(commandShiftV)
        settings[.cancel] = .on(commandPeriod)
        settings[.dictate] = .on(fnAlone)

        #expect(settings == ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(commandShiftV), cancel: .on(commandPeriod)))
        #expect(settings[.dictate] == .on(fnAlone))
        #expect(settings[.pasteLast] == .on(commandShiftV))
        #expect(settings[.cancel] == .on(commandPeriod))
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
private let commandPeriod = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(command: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_Period))!))
private let escapeTwice = ShortcutTrigger.doubleTap(.key(.escape))
private let optionEscape = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: .escape))
private let controlEscape = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(control: .either), key: .escape))
private let fnEscape = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(function: true), key: .escape))
private let commandShiftEscape = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(shift: .either, command: .either), key: .escape))
private let controlX = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(control: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_X))!))
private let commandShiftV = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(shift: .either, command: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_V))!))
