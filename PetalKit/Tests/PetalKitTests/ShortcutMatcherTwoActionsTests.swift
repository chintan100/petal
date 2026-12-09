import Carbon.HIToolbox
import Shared
@testable import ShortcutClient
import Testing

struct ShortcutMatcherTwoActionsTests {
    @Test(arguments: scenarios)
    func `two actions served at once each fire on their own trigger`(scenario: Scenario) {
        scenario.run()
    }
}

private let scenarios: [Scenario] = [
    Scenario("a chord on the modifier of a lone modifier, pressed at once, fires only the chord", [.dictate: .rightCommand, .pasteLast: .rightCommandV], [
        .at(0, .press(.rightCommand)),
        .at(0.05, .keyDown(kVK_ANSI_V), .pressed(.pasteLast, at: 0.05), swallow: true),
        .at(0.1, .keyUp(kVK_ANSI_V), .released(.pasteLast, at: 0.1), swallow: true),
        .at(0.3, .release(.rightCommand)),
        .at(0.5, .advance),
    ]),
    Scenario("a chord on the modifier of a lone modifier held past its settle window abandons the lone modifier", [.dictate: .rightCommand, .pasteLast: .rightCommandV], [
        .at(0, .press(.rightCommand)),
        .at(0.15, .advance, .pressed(.dictate, at: 0)),
        .at(0.4, .keyDown(kVK_ANSI_V), .abandoned(.dictate), .pressed(.pasteLast, at: 0.4), swallow: true),
        .at(0.5, .keyUp(kVK_ANSI_V), .released(.pasteLast, at: 0.5), swallow: true),
        .at(0.6, .release(.rightCommand)),
    ]),
    Scenario("a lone modifier gives way to the chord on it that the other action holds, and fires when tapped alone", [.dictate: .rightCommandV, .pasteLast: .rightCommand], [
        .at(0, .press(.rightCommand)),
        .at(0.15, .advance, .pressed(.pasteLast, at: 0)),
        .at(0.4, .keyDown(kVK_ANSI_V), .pressed(.dictate, at: 0.4), .abandoned(.pasteLast), swallow: true),
        .at(0.5, .keyUp(kVK_ANSI_V), .released(.dictate, at: 0.5), swallow: true),
        .at(0.6, .release(.rightCommand)),
        .at(1, .press(.rightCommand)),
        .at(1.1, .release(.rightCommand), .pressed(.pasteLast, at: 1), .released(.pasteLast, at: 1.1)),
    ]),
    Scenario("two double-taps each fire on their own key, and a tap of the other key in between fires neither", [.dictate: .commandTwice, .pasteLast: .fnTwice], [
        .at(0, .press(.leftCommand)),
        .at(0.05, .release(.leftCommand)),
        .at(0.1, .press(.leftCommand), .pressed(.dictate, at: 0.1)),
        .at(0.15, .release(.leftCommand), .released(.dictate, at: 0.15)),
        .at(1, .press(.function)),
        .at(1.05, .release(.function)),
        .at(1.1, .press(.function), .pressed(.pasteLast, at: 1.1)),
        .at(1.15, .release(.function), .released(.pasteLast, at: 1.15)),
        .at(2, .press(.function)),
        .at(2.05, .release(.function)),
        .at(2.1, .press(.leftCommand)),
        .at(2.15, .release(.leftCommand)),
        .at(2.2, .press(.function)),
        .at(2.25, .release(.function)),
    ]),
    Scenario("the two sides of one modifier are two double-taps", [.dictate: .rightCommandTwice, .pasteLast: .leftCommandTwice], [
        .at(0, .press(.rightCommand)),
        .at(0.05, .release(.rightCommand)),
        .at(0.1, .press(.rightCommand), .pressed(.dictate, at: 0.1)),
        .at(0.15, .release(.rightCommand), .released(.dictate, at: 0.15)),
        .at(1, .press(.leftCommand)),
        .at(1.05, .release(.leftCommand)),
        .at(1.1, .press(.leftCommand), .pressed(.pasteLast, at: 1.1)),
        .at(1.15, .release(.leftCommand), .released(.pasteLast, at: 1.15)),
    ]),
    Scenario("two chords on one key with other modifiers each fire and swallow alone", [.dictate: .rightOptionSpace, .pasteLast: .fnSpace], [
        .at(0, .press(.rightOption)),
        .at(0.1, .keyDown(kVK_Space), .pressed(.dictate, at: 0.1), swallow: true),
        .at(0.2, .keyUp(kVK_Space), .released(.dictate, at: 0.2), swallow: true),
        .at(0.3, .release(.rightOption)),
        .at(1, .press(.function)),
        .at(1.2, .keyDown(kVK_Space), .pressed(.pasteLast, at: 1.2), swallow: true),
        .at(1.3, .keyUp(kVK_Space), .released(.pasteLast, at: 1.3), swallow: true),
        .at(1.4, .release(.function)),
    ]),
]
