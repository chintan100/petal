import Shared
@testable import ShortcutClient
import Testing

@Suite(.timeLimit(.minutes(1)))
struct EventTapHealthTests {
    private let rig = EventTapRig()

    private var health: [ShortcutAction: ShortcutHealth] { rig.host.health() }

    @Test(arguments: [ShortcutTrigger.fn, .rightCommand, .controlOption, .rightOptionSpace, .fnSpace, .commandTwice, .fnTwice, .aTwice])
    func `every trigger is live on a tap with Accessibility`(trigger: ShortcutTrigger) {
        rig.serve(trigger)

        #expect(health == [.dictate: .live])
    }

    @Test(arguments: [ShortcutTrigger.fn, .rightOptionSpace, .aTwice])
    func `without Accessibility and without Input Monitoring a trigger needs the permission`(trigger: ShortcutTrigger) {
        rig.serve(trigger, accessibilityGranted: false)

        #expect(health == [.dictate: .needsPermission])
    }

    @Test(arguments: [
        (ShortcutTrigger.fn, ShortcutHealth.live),
        (.rightCommand, .live),
        (.controlOption, .live),
        (.commandTwice, .live),
        (.fnTwice, .live),
        (.aTwice, .live),
        (.rightOptionSpace, .keyReachesFrontApp),
        (.fnSpace, .keyReachesFrontApp),
        (.rightControlF13, .keyReachesFrontApp),
    ])
    func `with Input Monitoring and without Accessibility only a chord with a key lets its key through`(
        trigger: ShortcutTrigger,
        expected: ShortcutHealth
    ) {
        rig.system.update { $0.canListen = true }
        rig.serve(trigger, accessibilityGranted: false)

        #expect(health == [.dictate: expected])
    }

    @Test
    func `two actions on one tap each have their own health`() {
        rig.system.update { $0.canListen = true }
        rig.serve([.dictate: .fn, .pasteLast: .rightOptionSpace], accessibilityGranted: false)

        #expect(health == [.dictate: .live, .pasteLast: .keyReachesFrontApp])
    }

    @Test
    func `a tap that the system refuses is not listening, and the serve that makes one is live`() {
        rig.system.update { $0.makesTaps = false }
        rig.serve(.fn)
        #expect(health == [.dictate: .notListening])

        rig.system.update { $0.makesTaps = true }
        rig.serve(.fn)
        #expect(health == [.dictate: .live])
    }

    @Test
    func `the disable limit leaves the trigger not listening until the back-off is over and a serve makes a tap`() {
        rig.serve(.fn)
        for _ in 1...4 { rig.disableTap() }
        rig.wait(for: "the tap to go") { $0.taps.map(\.isRemoved) == [true] }
        rig.waitForThreadToEnd()
        rig.sync()
        #expect(health == [.dictate: .notListening])

        rig.system.update { $0.time += 59.9 }
        rig.serve(.fn)
        #expect(health == [.dictate: .notListening])

        rig.system.update { $0.time += 0.2 }
        rig.serve(.fn)
        #expect(health == [.dictate: .live])
    }

    @Test
    func `granting Accessibility makes a trigger that needed a permission live`() {
        rig.serve(.fn, accessibilityGranted: false)
        #expect(health == [.dictate: .needsPermission])

        rig.serve(.fn)
        #expect(health == [.dictate: .live])
    }

    @Test
    func `granting Accessibility after Input Monitoring hides the key of the chord`() {
        rig.system.update { $0.canListen = true }
        rig.serve(.rightOptionSpace, accessibilityGranted: false)
        #expect(health == [.dictate: .keyReachesFrontApp])

        rig.serve(.rightOptionSpace)
        #expect(health == [.dictate: .live])
    }

    @Test
    func `losing Accessibility needs the permission as soon as it is served`() {
        rig.serve(.fn)
        rig.serve(.fn, accessibilityGranted: false)

        #expect(health == [.dictate: .needsPermission])
    }

    @Test
    func `a tap that the system disabled after Accessibility went lets the key through while Input Monitoring is granted`() {
        rig.system.update { $0.canListen = true }
        rig.serve(.rightOptionSpace)

        rig.system.update { $0.isTrusted = false }
        rig.disableTap()
        rig.sync()

        #expect(health == [.dictate: .keyReachesFrontApp])
    }

    @Test
    func `a tap that the system disabled after Accessibility went needs the permission without Input Monitoring`() {
        rig.serve(.rightOptionSpace)

        rig.system.update { $0.isTrusted = false }
        rig.disableTap()
        rig.wait(for: "the tap to go") { $0.taps.map(\.isRemoved) == [true] }
        rig.waitForThreadToEnd()

        #expect(health == [.dictate: .needsPermission])
    }

    @Test
    func `a permission that comes back before the tap's thread catches up leaves the trigger live`() {
        rig.serve(.fn)
        let release = rig.holdThread()

        rig.host.serve([.dictate: .fn], accessibilityGranted: false)
        rig.host.serve([.dictate: .fn], accessibilityGranted: true)
        release()
        rig.sync()

        #expect(health == [.dictate: .live])
        #expect(rig.taps.map(\.isRemoved) == [false])
    }

    @Test
    func `a trigger served without any permission still needs it until the tap's thread has answered the serve that brings it back`() {
        rig.serve(.fn)
        rig.serve(.fn, accessibilityGranted: false)
        let release = rig.holdThread()

        rig.host.serve([.dictate: .fn], accessibilityGranted: true)
        #expect(health == [.dictate: .needsPermission])

        release()
        rig.sync()
        #expect(health == [.dictate: .live])
    }

    @Test
    func `a new trigger is missing until the tap's thread has answered for it`() {
        rig.serve(.fn)
        let release = rig.holdThread()

        rig.host.serve([.dictate: .rightCommand], accessibilityGranted: true)
        #expect(health == [:])

        release()
        rig.sync()
        #expect(health == [.dictate: .live])
    }

    @Test
    func `an action that is no longer served has no health`() {
        rig.serve(.fn)
        rig.serve(nil)

        #expect(health == [:])
    }
}
