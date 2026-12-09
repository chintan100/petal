import Carbon.HIToolbox
import Shared
@testable import ShortcutClient
import SwiftUI
import Testing

@MainActor
struct RecorderFaceTests {
    @Test
    func `with no shortcut the recorder offers to record and has no trailing control`() {
        expect(nil, .idle, shows: .record, trailing: nil)
        expect(nil, .confirmed, shows: .record, trailing: nil)
    }

    @Test
    func `a stored shortcut shows its key caps and a control that clears it`() {
        expect(fnAlone, .idle, shows: .keys(["fn"]), trailing: .clear)
        expect(.doubleTap(.function), .idle, shows: .keys(["fn", "fn"]), trailing: .clear)
        expect(rightOptionSpace, .idle, shows: .keys(["Right ⌥", "Space"]), trailing: .clear)
    }

    @Test
    func `a stored shortcut that gives way to another action's still shows, with a control that clears it`() {
        let settings = ShortcutSettings(dictate: .on(rightOptionSpace), pasteLast: .on(rightOptionSpace))
        let face = RecorderFace(for: .pasteLast, in: settings, phase: .idle) { $0.keyCaps { _ in nil } }

        #expect(settings.service(of: .pasteLast) == .yields(rightOptionSpace, to: .dictate))
        #expect(face.content == .keys(["Right ⌥", "Space"]))
        #expect(face.trailing == .clear)
    }

    @Test
    func `a stored shortcut that its own action refuses shows as none, with nothing to clear`() {
        let settings = ShortcutSettings(pasteLast: .on(spaceTwice))
        let face = RecorderFace(for: .pasteLast, in: settings, phase: .idle) { $0.keyCaps { _ in nil } }

        #expect(settings.service(of: .pasteLast) == .off)
        #expect(face.content == .record)
        #expect(face.trailing == nil)
    }

    @Test
    func `a recorder reads its own shortcut from its binding, and the other from the settings it is given`() {
        let recorder = ShortcutRecorder(
            setting: .constant(.on(rightOptionSpace)),
            for: .pasteLast,
            among: ShortcutSettings(dictate: .on(fnAlone)),
            suspend: { nil }
        )

        #expect(recorder.settings == ShortcutSettings(dictate: .on(fnAlone), pasteLast: .on(rightOptionSpace)))
    }

    @Test
    func `right after a recording the trailing control confirms and does not clear`() {
        expect(fnAlone, .confirmed, shows: .keys(["fn"]), trailing: .confirmed)
    }

    @Test
    func `while listening the recorder shows the prompt, the keys so far or the hint, and a control that cancels`() {
        var keyboard = ShortcutKeyboard()
        var recording = ShortcutRecording(for: .dictate, in: ShortcutSettings(), keysDown: [])
        expect(fnAlone, .listening(recording), shows: .prompt, trailing: .cancel)

        recording.handle(keyboard.press(.leftControl, at: 0), keysDown: keyboard.keysDown)
        recording.handle(keyboard.press(.rightOption, at: 0.1), keysDown: keyboard.keysDown)
        expect(fnAlone, .listening(recording), shows: .keys(["⌃", "Right ⌥"]), trailing: .cancel)

        keyboard = ShortcutKeyboard()
        recording = ShortcutRecording(for: .dictate, in: ShortcutSettings(), keysDown: [])
        recording.handle(keyboard.press(KeyCode(rawValue: UInt16(kVK_ANSI_A))!, at: 1), keysDown: keyboard.keysDown)
        recording.handle(keyboard.release(KeyCode(rawValue: UInt16(kVK_ANSI_A))!, at: 1.1), keysDown: keyboard.keysDown)
        recording.advance(to: 2, keysDown: keyboard.keysDown)
        expect(nil, .listening(recording), shows: .prompt, trailing: .cancel, hint: .trigger(.needsModifier))
    }

    @Test(arguments: [
        (ShortcutRecording.Refusal.trigger(.needsModifier), "Add ⌃, ⌥, ⌘ or fn to this key."),
        (.trigger(.needsKey), "Add a key, such as Space or a letter."),
        (.trigger(.alsoFires(.dictate)), "Conflicts with the dictation shortcut."),
        (.trigger(.alsoFires(.pasteLast)), "Conflicts with the paste shortcut."),
        (.trigger(.alsoFires(.cancel)), "Conflicts with the cancel shortcut."),
        (.trigger(.usedDuringRecording), "Petal uses that key during a recording."),
        (.bothSides, "Use one side of that modifier."),
        (.keyTaken, "macOS or another app uses that key."),
    ])
    func `each refusal shows the hint that says what to change`(refusal: ShortcutRecording.Refusal, hint: String) {
        #expect(refusal.text == hint)
    }

    @Test
    func `the cross cancels or clears and the checkmark confirms`() {
        #expect(RecorderFace.Trailing.cancel.symbolName == "xmark.circle.fill")
        #expect(RecorderFace.Trailing.clear.symbolName == "xmark.circle.fill")
        #expect(RecorderFace.Trailing.confirmed.symbolName == "checkmark.circle.fill")
    }

    private func expect(
        _ trigger: ShortcutTrigger?, _ phase: ShortcutCapture.Phase, shows content: RecorderFace.Content, trailing: RecorderFace.Trailing?,
        hint: ShortcutRecording.Refusal? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let settings = ShortcutSettings(dictate: trigger.map(ShortcutSetting.on) ?? .off)
        let face = RecorderFace(for: .dictate, in: settings, phase: phase) { $0.keyCaps { _ in nil } }

        #expect(face.content == content, sourceLocation: sourceLocation)
        #expect(face.trailing == trailing, sourceLocation: sourceLocation)
        #expect(face.hint == hint, sourceLocation: sourceLocation)
    }
}

private let fnAlone = ShortcutTrigger.chord(SingleKey.function.chord)
private let rightOptionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .right), key: KeyCode(rawValue: UInt16(kVK_Space))!))
private let spaceTwice = ShortcutTrigger.doubleTap(.key(KeyCode(rawValue: UInt16(kVK_Space))!))
