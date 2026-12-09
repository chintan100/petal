import Carbon.HIToolbox
import Shared
import ShortcutClient
import Testing
@testable import AppFeature

struct ShortcutNoticeTests {
    @Test(arguments: [
        (ShortcutFacts(service: .yields(.optionSpace, to: .dictate), health: nil), ShortcutNotice.yields(to: .dictate)),
        (ShortcutFacts(service: .yields(.optionSpace, to: .dictate), health: .needsPermission, isSecureInputEnabled: true), .yields(to: .dictate)),
        (ShortcutFacts(service: .off, health: .needsPermission, isSecureInputEnabled: true, globeKeyAction: .showEmojiAndSymbols), nil),
    ] as [(ShortcutFacts, ShortcutNotice?)])
    func `a shortcut that gives way to another action's says so whatever the engine says, and no shortcut has no line`(
        facts: ShortcutFacts,
        expected: ShortcutNotice?
    ) {
        #expect(ShortcutNotice(facts) == expected)
    }

    @Test
    func `the line of a shortcut that gives way names the shortcut it conflicts with`() {
        #expect(ShortcutNotice.yields(to: .dictate).message == "This shortcut conflicts with the dictation shortcut, so it is off. Choose another one.")
        #expect(ShortcutNotice.yields(to: .pasteLast).message == "This shortcut conflicts with the paste shortcut, so it is off. Choose another one.")
        #expect(ShortcutNotice.yields(to: .cancel).message == "This shortcut conflicts with the cancel shortcut, so it is off. Choose another one.")
    }

    @Test(arguments: [
        (facts(.fn, .needsPermission, secureInput: true, globe: .showEmojiAndSymbols), .needsAccessibility),
        (facts(.rightOptionSpace, .needsPermission), .needsAccessibility),
        (facts(.rightOptionSpace, .notListening, secureInput: true), .notListening),
        (facts(.fnTwice, .notListening, globe: .startDictation), .notListening),
        (facts(.optionSpace, .hotKeyRefused), .hotKeyRefused),
        (facts(.optionSpace, .live), nil),
        (facts(.fn, .live), nil),
        (facts(.rightCommand, .live, globe: .changeInputSource), nil),
    ] as [(ShortcutFacts, ShortcutNotice?)])
    func `a shortcut that cannot work says why, before anything else`(facts: ShortcutFacts, expected: ShortcutNotice?) {
        #expect(ShortcutNotice(facts) == expected)
    }

    @Test(arguments: [
        facts(.fn, nil, globe: .showEmojiAndSymbols),
        facts(.fnTwice, nil, secureInput: true, globe: .startDictation),
        facts(.rightOptionSpace, nil, secureInput: true),
        facts(.optionSpace, nil),
    ])
    func `a shortcut that the engine has not answered for has no line`(facts: ShortcutFacts) {
        #expect(ShortcutNotice(facts) == nil)
    }

    @Test(arguments: [
        (facts(.rightOptionSpace, .live, secureInput: true), .secureInputStopsShortcut),
        (facts(.rightOptionSpace, .keyReachesFrontApp, secureInput: true), .secureInputStopsShortcut),
        (facts(.fnSpace, .live, secureInput: true), .secureInputStopsShortcut),
        (facts(.aTwice, .live, secureInput: true), .secureInputStopsShortcut),
        (facts(.fn, .live, secureInput: true), .secureInputHidesOtherKeys),
        (facts(.fn, .live, secureInput: true, globe: .showEmojiAndSymbols), .secureInputHidesOtherKeys),
        (facts(.controlOption, .live, secureInput: true), .secureInputHidesOtherKeys),
        (facts(.commandTwice, .live, secureInput: true), .secureInputHidesOtherKeys),
        (facts(.fnTwice, .live, secureInput: true), .secureInputHidesOtherKeys),
        (facts(.optionSpace, .live, secureInput: true), nil),
    ] as [(ShortcutFacts, ShortcutNotice?)])
    func `while Secure Input is on, a trigger on the event tap with a key does not work, and one without a key also starts with other keys`(
        facts: ShortcutFacts,
        expected: ShortcutNotice?
    ) {
        #expect(ShortcutNotice(facts) == expected)
    }

    @Test(arguments: [
        (facts(.rightOptionSpace, .keyReachesFrontApp), .keyReachesFrontApp),
        (facts(.rightControlF13, .keyReachesFrontApp, globe: .showEmojiAndSymbols), .keyReachesFrontApp),
        (facts(.rightOptionSpace, .live), nil),
    ] as [(ShortcutFacts, ShortcutNotice?)])
    func `a chord whose key the tap cannot hide says that the front app receives it too`(facts: ShortcutFacts, expected: ShortcutNotice?) {
        #expect(ShortcutNotice(facts) == expected)
    }

    @Test(arguments: [
        (facts(.fn, .live, globe: .changeInputSource), .fnChangesInputSource),
        (facts(.fn, .live, globe: .showEmojiAndSymbols), .fnShowsEmoji),
        (facts(.fn, .live, globe: .startDictation), nil),
        (facts(.fn, .live, globe: .nothing), nil),
        (facts(.fn, .live, globe: nil), nil),
        (facts(.fnTwice, .live, globe: .changeInputSource), .fnChangesInputSource),
        (facts(.fnTwice, .live, globe: .showEmojiAndSymbols), .fnShowsEmoji),
        (facts(.fnTwice, .live, globe: .startDictation), .fnStartsDictation),
        (facts(.fnTwice, .live, globe: .nothing), nil),
        (facts(.fnControl, .live, globe: .showEmojiAndSymbols), nil),
        (facts(.fnSpace, .live, globe: .showEmojiAndSymbols), nil),
        (facts(.commandTwice, .live, globe: .startDictation), nil),
    ] as [(ShortcutFacts, ShortcutNotice?)])
    func `fn alone or twice says what macOS does with the Globe key too, and dictation only for fn twice`(
        facts: ShortcutFacts,
        expected: ShortcutNotice?
    ) {
        #expect(ShortcutNotice(facts) == expected)
    }
}

private func facts(
    _ trigger: ShortcutTrigger,
    _ health: ShortcutHealth?,
    secureInput: Bool = false,
    globe: GlobeKeyAction? = nil
) -> ShortcutFacts {
    ShortcutFacts(service: .served(trigger), health: health, isSecureInputEnabled: secureInput, globeKeyAction: globe)
}

private extension ShortcutTrigger {
    static let optionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: KeyCode(rawValue: UInt16(kVK_Space))!))
}
