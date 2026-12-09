import AudioClient
import Carbon.HIToolbox
import CustomDump
import DependenciesTestSupport
import DownloadClient
import FloatingCapsuleClient
import Foundation
import HistoryClient
import KeyboardClient
import LogClient
import PasteClient
import PermissionsClient
import Shared
@testable import ShortcutClient
import SoundClient
import Synchronization
import SystemContextClient
import Testing
import TranscriptionClient
@testable import AppFeature

@MainActor
@Suite(.dependencies, .timeLimit(.minutes(1)))
struct AppFeatureRecordingTests {
    @Test
    func `releasing a held shortcut during the permission prompt still transcribes the intended model once`() async {
        let permission = AsyncGate()
        let capturedModels = Mutex<[ModelOption]>([])
        let starts = Mutex(0)
        let capture = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = makeModel {
            $0.continuousClock = ImmediateClock()
            $0.permissionsClient.requestMicrophonePermission = {
                await permission.wait()
                return true
            }
            $0.audioClient.startRecording = { _ in starts.withLock { $0 += 1 } }
            $0.audioClient.isRecording = { true }
            $0.audioClient.stopRecording = { capture }
            $0.systemContextClient.focusedApp = { nil }
            $0.transcriptionClient.audioDurationSeconds = { _ in 1 }
            $0.transcriptionClient.transcribe = { _, option, _ in
                capturedModels.withLock { $0.append(option) }
                return ""
            }
            $0.historyClient.persistArtifacts = { _ in nil }
            $0.historyClient.appendEntry = { $0.currentDays }
        }

        let pressing = Task { await model.pushToTalkKeyDown(at: pressTime) }
        await permission.waitUntilWaiting()
        await model.handleDeepLink(.start)
        model.selectedModelID = ModelOption.whisperLargeV3Turbo.rawValue
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(2))
        await permission.open()
        await pressing.value

        #expect(starts.withLock { $0 } == 1)
        expectNoDifference(capturedModels.withLock { $0 }, [.defaultOption])
        expectNoDifference(model.selectedModelOption, .whisperLargeV3Turbo)
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `a late partial transcript from the previous recording cannot replace the active one`() async throws {
        typealias PartialTranscript = @Sendable (String) async -> Void
        let callbacks = AsyncStream<PartialTranscript>.makeStream()
        defer { callbacks.continuation.finish() }
        let displayed = Mutex<[String]>([])
        let model = makeModel {
            $0.transcriptionClient.transcribeStream = { _, _, update in
                callbacks.continuation.yield(update)
                return ""
            }
            $0.floatingCapsuleClient.updateLiveTranscript = { text in displayed.withLock { $0.append(text) } }
        }
        model.modelDownloadViewModel.$selectedModelID.withLock { $0 = ModelOption.parakeetUnified06B.rawValue }
        var iterator = callbacks.stream.makeAsyncIterator()
        await model.pushToTalkKeyDown(at: pressTime)
        let previous = try #require(await iterator.next())
        await model.handleDeepLink(.stop)

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        let current = try #require(await iterator.next())
        await current("current words")
        await previous("stale words")

        expectNoDifference(displayed.withLock { $0 }, ["current words"])
        await model.handleDeepLink(.stop)
    }

    @Test
    func `a deep link timeout is visible while the audio device is still rolling back`() async {
        let clock = TestClock()
        let capture = AsyncGate()
        let rollback = AsyncGate()
        let starts = Mutex(0)
        let model = makeModel {
            $0.continuousClock = clock
            $0.transcriptionClient.prepareModelIfNeeded = { _ in }
            $0.audioClient.startRecording = { _ in
                let attempt = starts.withLock {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { await capture.wait() }
            }
            $0.audioClient.cancelRecording = { await rollback.wait() }
        }

        let start = Task { await model.handleDeepLink(.start) }
        await capture.waitUntilWaiting()
        await clock.advance(by: .seconds(12))
        await rollback.waitUntilWaiting()
        expectNoDifference(model.sessionState, .error("Timed out after 12s waiting for audio capture to start."))
        await model.handleDeepLink(.start)
        #expect(starts.withLock { $0 } == 1)

        start.cancel()
        await capture.open()
        await rollback.open()
        await start.value
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `system audio ducking starts before capture and restores if capture fails`() async {
        struct StartFailure: LocalizedError {
            var errorDescription: String? { "mic unavailable" }
        }

        let events = Mutex<[String]>([])
        let model = makeModel {
            $0.continuousClock = ImmediateClock()
            $0.playbackDuckingClient.startDucking = { events.withLock { $0.append("startDucking") } }
            $0.playbackDuckingClient.stopDucking = { events.withLock { $0.append("stopDucking") } }
            $0.audioClient.startRecording = { _ in
                events.withLock { $0.append("startRecording") }
                throw StartFailure()
            }
            $0.audioClient.cancelRecording = { events.withLock { $0.append("cancelRecording") } }
        }
        model.$duckSystemAudioDuringRecording.withLock { $0 = true }

        await model.pushToTalkKeyDown(at: pressTime)

        expectNoDifference(events.withLock { $0 }, ["startDucking", "startRecording", "cancelRecording", "stopDucking"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `a quick tap delivered late with its true times latches the recording`() async {
        let log = RecordingLog()
        let start = AsyncGate()
        let model = makeRecordingModel(log: log) {
            $0.date.now = pressTime.addingTimeInterval(5)
            $0.audioClient.startRecording = { _ in
                log.append("start")
                await start.wait()
            }
        }

        let pressing = Task { await model.pushToTalkKeyDown(at: pressTime) }
        await start.waitUntilWaiting()
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
        await start.open()
        await pressing.value

        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)
        await model.handleDeepLink(.stop)
    }

    @Test
    func `a held shortcut stops the recording when it is released`() async {
        let log = RecordingLog()
        let model = makeRecordingModel(log: log)

        await model.pushToTalkKeyDown(at: pressTime)
        expectNoDifference(model.sessionState, .recording)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))

        expectNoDifference(log.entries, ["start", "stop"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test(arguments: [0.1, 0.29])
    func `a tap in Hold mode records less than 0.3 s and ends as a cancel ends, with no transcription, history entry or error`(recorded: TimeInterval) async {
        let log = RecordingLog()
        let model = makeMeasuredRecordingModel(log: log, recorded: recorded)
        model.$shortcutActivation.withLock { $0 = .hold }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        expectNoDifference(log.entries, ["start", "stop", "cancel", "unduck", "hide"])
        expectNoDifference(model.sessionState, .idle)
        expectNoDifference(model.menuTransientMessage, nil)
    }

    @Test(arguments: [0.3, 0])
    func `a double tap that records 0.3 s is transcribed, and so is one whose recording length cannot be read`(recorded: TimeInterval) async {
        let log = RecordingLog()
        let model = makeMeasuredRecordingModel(log: log, recorded: recorded)

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.05))
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(0.15))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.2))

        expectNoDifference(log.entries, ["start", "stop", "unduck", "transcribe", "history", "hide"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test(arguments: [0, 0.29])
    func `a recording stopped before the microphone delivers audio ends as a cancel ends, however long the microphone took to start`(
        captured: TimeInterval
    ) async {
        let log = RecordingLog()
        let time = LockIsolated(pressTime)
        let model = makeMeasuredRecordingModel(log: log, recorded: 1) {
            $0.date = DateGenerator { time.value }
            $0.audioClient.startRecording = { _ in
                log.append("start")
                time.withValue { $0 += 2 }
            }
            $0.audioClient.stopRecording = {
                log.append("stop")
                throw NoAudio()
            }
        }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.05))
        time.withValue { $0 += captured }
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(0.15))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.2))

        expectNoDifference(log.entries, ["start", "stop", "cancel", "unduck", "hide"])
        expectNoDifference(model.sessionState, .idle)
        expectNoDifference(model.menuTransientMessage, nil)
    }

    @Test(arguments: [0.31, 5])
    func `a recording that ran long enough to hold speech and holds no audio shows that transcription failed`(captured: TimeInterval) async {
        let log = RecordingLog()
        let time = LockIsolated(pressTime)
        let model = makeMeasuredRecordingModel(log: log, recorded: 1) {
            $0.date = DateGenerator { time.value }
            $0.logClient.error = { _, _ in }
            $0.audioClient.stopRecording = {
                log.append("stop")
                throw NoAudio()
            }
        }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.05))
        time.withValue { $0 += captured }
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(0.15))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.2))

        expectNoDifference(log.entries, ["start", "stop", "cancel", "unduck", "error", "hide"])
        expectNoDifference(model.menuTransientMessage, "Transcription failed")
    }

    @Test
    func `a hands-free recording keeps running on the press and stops on the release`() async {
        let log = RecordingLog()
        let model = makeRecordingModel(log: log)
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(5.1))

        expectNoDifference(log.entries, ["start", "stop"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `an abandoned press disarms the stop and leaves a hands-free recording running`() async {
        let log = RecordingLog()
        let model = makeRecordingModel(log: log)
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        await model.pushToTalkAbandoned()
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(5.1))
        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(9))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(9.1))
        expectNoDifference(log.entries, ["start", "stop"])
    }

    @Test
    func `a press while the cancel prompt shows dismisses the prompt, and its release stops a hands-free recording`() async throws {
        let log = RecordingLog()
        let prompt = AsyncGate()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeRecordingModel(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.floatingCapsuleClient.showCancelConfirmation = { await prompt.wait() }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        #expect(keyPressed(.escape))
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        #expect(!keyPressed(.character("y")))
        expectNoDifference(log.entries, ["start"])
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(5.1))

        expectNoDifference(log.entries, ["start", "stop"])
        await prompt.open()
    }

    @Test(arguments: ShortcutActivation.allCases)
    func `the cancel prompt owns the recording in every mode, so a release while it shows keeps the recording running until the next press and release`(activation: ShortcutActivation) async throws {
        let log = RecordingLog()
        let prompt = AsyncGate()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeRecordingModel(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.floatingCapsuleClient.showCancelConfirmation = { await prompt.wait() }
        }
        model.$shortcutActivation.withLock { $0 = activation }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)

        #expect(keyPressed(.escape))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))
        expectNoDifference(model.sessionState, .recording)
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        await model.pushToTalkAbandoned()
        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(8))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(8.1))
        expectNoDifference(log.entries, ["start", "stop"])
        await prompt.open()
    }

    @Test
    func `a release while the cancel prompt shows does not perform the stop that its press armed`() async throws {
        let log = RecordingLog()
        let prompt = AsyncGate()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeRecordingModel(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.floatingCapsuleClient.showCancelConfirmation = { await prompt.wait() }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        #expect(keyPressed(.escape))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(5.1))
        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(8))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(8.1))
        expectNoDifference(log.entries, ["start", "stop"])
        await prompt.open()
    }

    @Test(arguments: ShortcutActivation.allCases)
    func `an abandoned press cancels the recording it started in every mode`(activation: ShortcutActivation) async {
        let log = RecordingLog()
        let model = makeRecordingModel(log: log)
        model.$shortcutActivation.withLock { $0 = activation }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkAbandoned()

        expectNoDifference(log.entries, ["start", "cancel"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `an abandoned press cancels the recording it started while the start is still in flight`() async {
        let log = RecordingLog()
        let start = AsyncGate()
        let model = makeRecordingModel(log: log) {
            $0.audioClient.startRecording = { _ in
                log.append("start")
                await start.wait()
            }
        }

        let pressing = Task { await model.pushToTalkKeyDown(at: pressTime) }
        await start.waitUntilWaiting()
        await model.pushToTalkAbandoned()
        await start.open()
        await pressing.value

        expectNoDifference(log.entries, ["start", "cancel"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `in Hold mode every release stops the recording`() async {
        for heldFor in [0.1, 3.0] {
            let log = RecordingLog()
            let model = makeRecordingModel(log: log)
            model.$shortcutActivation.withLock { $0 = .hold }

            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(heldFor))

            expectNoDifference(log.entries, ["start", "stop"])
            expectNoDifference(model.sessionState, .idle)
        }
    }

    @Test
    func `in Toggle mode the first release keeps the recording running however long the hold was`() async {
        for heldFor in [0.1, 3.0] {
            let log = RecordingLog()
            let model = makeRecordingModel(log: log)
            model.$shortcutActivation.withLock { $0 = .toggle }

            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(heldFor))
            expectNoDifference(log.entries, ["start"])
            expectNoDifference(model.sessionState, .recording)

            await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(10))
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(10.1))
            expectNoDifference(log.entries, ["start", "stop"])
            expectNoDifference(model.sessionState, .idle)
        }
    }

    @Test
    func `in the default Hold or Toggle mode the chosen hold duration decides whether a release keeps the recording running`() async {
        for (heldFor, keepsRunning) in [(0.25, true), (0.35, false)] {
            let log = RecordingLog()
            let model = makeRecordingModel(log: log)
            model.$pushToTalkThreshold.withLock { $0 = .brief }

            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(heldFor))

            expectNoDifference(log.entries, keepsRunning ? ["start"] : ["start", "stop"])
            expectNoDifference(model.sessionState, keepsRunning ? .recording : .idle)
            await model.handleDeepLink(.stop)
        }
    }

    @Test(arguments: [("hold", 0.1, false), ("toggle", 3.0, true)])
    func `the activation mode stored under shortcut_activation decides what a release does`(stored: String, heldFor: TimeInterval, keepsRunning: Bool) async throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        store.set(stored, forKey: "shortcut_activation")
        let log = RecordingLog()
        let model = makeRecordingModel(log: log) { $0.defaultAppStorage = store }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(heldFor))

        expectNoDifference(log.entries, keepsRunning ? ["start"] : ["start", "stop"])
        await model.handleDeepLink(.stop)
    }

    @Test
    func `Settings shows the hold duration only in the default Hold or Toggle mode, the one mode that uses it`() {
        let model = makeModel { _ in }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        #expect(settings.shortcutActivation == .holdOrToggle)

        let shown = ShortcutActivation.allCases.filter { activation in
            settings.$shortcutActivation.withLock { $0 = activation }
            return settings.showsHoldDuration
        }

        #expect(shown == [.holdOrToggle])
    }

    @Test
    func `a recording started by a deep link stops when the shortcut is pressed and released`() async {
        let log = RecordingLog()
        let model = makeDeepLinkRecordingModel(log: log)
        await model.handleDeepLink(.start)
        expectNoDifference(model.sessionState, .recording)

        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        expectNoDifference(log.entries, ["start"])
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(5.1))

        expectNoDifference(log.entries, ["start", "stop", "paste words"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `a recording started by a deep link keeps running through an abandoned press and through a release or abandon without a press`() async {
        let log = RecordingLog()
        let model = makeDeepLinkRecordingModel(log: log)
        await model.handleDeepLink(.start)

        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(1))
        await model.pushToTalkAbandoned()
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        await model.pushToTalkAbandoned()
        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)

        await model.handleDeepLink(.stop)
        expectNoDifference(log.entries, ["start", "stop", "paste words"])
    }

    @Test
    func `shortcut events before setup is complete start nothing and open setup`() async {
        let log = RecordingLog()
        let model = makeRecordingModel(log: log)
        model.$hasCompletedSetup.withLock { $0 = false }

        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        await model.pushToTalkAbandoned()

        expectNoDifference(log.entries, [])
        expectNoDifference(model.sessionState, .idle)
        expectNoDifference(model.menuTransientMessage, "Finish setup to record")
        #expect(model.onboardingModel != nil)
    }

    @Test
    func `the shortcut event stream drives presses, releases and abandoned presses`() async {
        let log = RecordingLog()
        let events = AsyncStream<ShortcutEvent>.makeStream()
        let model = makeRecordingModel(log: log) {
            $0.shortcutClient.events = { events.stream }
        }
        model.listenForShortcutEvents()

        events.continuation.yield(.pressed(.dictate, at: pressTime))
        await waitUntil { model.sessionState == .recording }
        events.continuation.yield(.released(.dictate, at: pressTime.addingTimeInterval(3)))
        await waitUntil { model.isIdle }
        events.continuation.yield(.pressed(.dictate, at: pressTime.addingTimeInterval(10)))
        await waitUntil { model.sessionState == .recording }
        events.continuation.yield(.abandoned(.dictate))
        await waitUntil { model.isIdle }
        events.continuation.finish()

        expectNoDifference(log.entries, ["start", "stop", "start", "cancel"])
    }

    @Test
    func `the stored shortcut is served with the Accessibility state, and nothing is served while it is off`() async {
        let served = Mutex<[Served]>([])
        let model = makeModel {
            $0.shortcutClient.serve = { triggers, granted in served.withLock { $0.append(Served(triggers, granted)) } }
            $0.permissionsClient.hasAccessibilityPermission = { true }
        }
        let fnTwice = ShortcutTrigger.doubleTap(.function)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnTwice) }

        model.serveShortcuts()
        await model.refreshPermissionStatusAsync()
        model.$pushToTalkShortcut.withLock { $0 = .off }
        model.serveShortcuts()

        expectNoDifference(served.withLock { $0 }, [
            Served([.dictate: fnTwice], false),
            Served([.dictate: fnTwice], true),
            Served([:], true),
        ])
    }

    @Test
    func `a stored trigger that its action refuses, such as a bare letter written by hand, is not served`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        let bareLetter = ShortcutSetting(rawValue: #"{"kind":"chord","key":0}"#)!
        model.$pushToTalkShortcut.withLock { $0 = bareLetter }
        model.$pasteLastTranscriptionShortcut.withLock { $0 = .on(.chord(SingleKey.function.chord)) }

        model.serveShortcuts()

        expectNoDifference(log.entries, [[:]])
    }

    @Test
    func `both stored shortcuts are served in one map, and nothing while a recorder captures`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$pasteLastTranscriptionShortcut.withLock { $0 = .on(commandShiftV) }

        let suspension = model.suspendShortcuts()
        model.serveShortcuts()
        suspension.end()
        suspension.end()

        expectNoDifference(log.entries, [[:], [:], [.dictate: fnAlone, .pasteLast: commandShiftV]])
    }

    @Test
    func `of two stored shortcuts that one gesture fires, only dictation's is served, and neither is cleared`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        model.$pasteLastTranscriptionShortcut.withLock { $0 = .on(optionSpace) }

        model.serveShortcuts()
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.serveShortcuts()

        expectNoDifference(log.entries, [[.dictate: optionSpace], [.dictate: fnAlone, .pasteLast: optionSpace]])
        #expect(model.pasteLastTranscriptionShortcut == .on(optionSpace))
    }

    @Test
    func `a capture that goes away without ending still lets shortcuts be served again`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }

        do { _ = model.suspendShortcuts() }

        expectNoDifference(log.entries, [[:], [.dictate: fnAlone]])
    }

    @Test
    func `shortcuts stay paused until every recorder has stopped capturing`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }

        let settings = model.suspendShortcuts()
        let onboarding = model.suspendShortcuts()
        settings.end()
        onboarding.end()

        expectNoDifference(log.entries, [[:], [:], [:], [.dictate: fnAlone]])
    }

    @Test
    func `the stored shortcut is served again on every permission poll`() async {
        let clock = TestClock()
        let served = Mutex(0)
        let model = makeModel {
            $0.continuousClock = clock
            $0.shortcutClient.serve = { _, _ in served.withLock { $0 += 1 } }
        }

        model.startPermissionMonitoring()
        await waitUntil { served.withLock { $0 } > 0 }
        let afterFirstPoll = served.withLock { $0 }
        await clock.advance(by: .seconds(10))
        await waitUntil { served.withLock { $0 } == afterFirstPoll + 1 }
        await clock.advance(by: .seconds(10))
        await waitUntil { served.withLock { $0 } == afterFirstPoll + 2 }
    }

    @Test
    func `a permission poll while a recorder captures serves no shortcut`() async {
        let clock = TestClock()
        let log = ServeLog()
        let model = makeModel {
            log.record(&$0)
            $0.continuousClock = clock
        }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        let suspension = model.suspendShortcuts()

        model.startPermissionMonitoring()
        await waitUntil { log.entries.count >= 2 }
        let afterFirstPoll = log.entries.count
        await clock.advance(by: .seconds(10))
        await waitUntil { log.entries.count > afterFirstPoll }

        #expect(log.entries.allSatisfy { $0 == [:] })
        suspension.end()
        #expect(log.entries.last == [.dictate: fnAlone])
    }

    @Test
    func `a shortcut recorded in Settings or Onboarding is stored and served at once`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        model.beginOnboardingFlow()
        let onboarding = model.onboardingModel!

        settings.storeShortcut(.on(fnAlone), for: .dictate)
        #expect(onboarding.shortcutSettings.dictate == .on(fnAlone))
        #expect(model.pushToTalkShortcut == .on(fnAlone))

        settings.storeShortcut(.on(commandShiftV), for: .pasteLast)
        #expect(onboarding.shortcutSettings.pasteLast == .on(commandShiftV))
        #expect(model.pasteLastTranscriptionShortcut == .on(commandShiftV))

        onboarding.storeShortcut(.on(.doubleTap(.function)), for: .dictate)
        #expect(settings.shortcutSettings.dictate == .on(.doubleTap(.function)))

        onboarding.storeShortcut(.off, for: .pasteLast)
        #expect(settings.shortcutSettings.pasteLast == .off)

        settings.storeShortcut(.off, for: .dictate)

        expectNoDifference(log.entries, [
            [.dictate: fnAlone],
            [.dictate: fnAlone, .pasteLast: commandShiftV],
            [.dictate: .doubleTap(.function), .pasteLast: commandShiftV],
            [.dictate: .doubleTap(.function)],
            [:],
        ])
    }

    @Test(arguments: ShortcutScreen.allCases, ShortcutAction.allCases)
    func `recording one shortcut in Settings or Onboarding keeps a stored value of another that this release cannot read`(
        screen: ShortcutScreen,
        recorded: ShortcutAction
    ) throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let later = #"{"kind":"mouse","button":4}"#
        let others = ShortcutAction.allCases.filter { $0 != recorded }
        for other in others {
            store.set(later, forKey: storageKey[other]!)
        }
        let model = makeModel { $0.defaultAppStorage = store }

        switch screen {
        case .settings:
            withDependencies(from: model) { SettingsViewModel(appModel: model) }.storeShortcut(.on(commandShiftV), for: recorded)
        case .onboarding:
            model.beginOnboardingFlow()
            model.onboardingModel!.storeShortcut(.on(commandShiftV), for: recorded)
        }

        #expect(store.string(forKey: storageKey[recorded]!).flatMap(ShortcutSetting.init(rawValue:)) == .on(commandShiftV))
        for other in others {
            #expect(store.string(forKey: storageKey[other]!) == later, "\(other)")
        }
    }

    @Test
    func `the recorders of Settings and Onboarding pause the shortcuts while they capture`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        model.beginOnboardingFlow()

        settings.suspendShortcuts().end()
        model.onboardingModel?.suspendShortcuts?()?.end()

        let pause: [[ShortcutAction: ShortcutTrigger]] = [[:], [.dictate: fnAlone]]
        expectNoDifference(log.entries, pause + pause)
    }

    @Test
    func `a paste shortcut pastes the last transcription when it is pressed, and not again when it is released`() async {
        let log = RecordingLog()
        let model = makeModel {
            $0.pasteClient.paste = { text, _ in
                log.append("paste \(text)")
                return .pasted
            }
        }
        model.lastTranscript = "words"

        await model.handleShortcutEvent(.pressed(.pasteLast, at: pressTime))
        #expect(log.entries == ["paste words"])
        await model.handleShortcutEvent(.released(.pasteLast, at: pressTime))
        await model.handleShortcutEvent(.abandoned(.pasteLast))

        #expect(log.entries == ["paste words"])
    }

    @Test
    func `a paste shortcut does nothing while a recording starts, runs or stops, and pastes once it is idle`() async {
        let log = RecordingLog()
        let starting = AsyncGate()
        let stopping = AsyncGate()
        let model = makeRecordingModel(log: log) {
            $0.audioClient.startRecording = { _ in
                log.append("start")
                await starting.wait()
            }
            $0.audioClient.stopRecording = {
                log.append("stop")
                await stopping.wait()
                return FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            }
            $0.pasteClient.paste = { text, _ in
                log.append("paste \(text)")
                return .pasted
            }
        }
        model.lastTranscript = "words"

        let press = Task { await model.handleShortcutEvent(.pressed(.dictate, at: pressTime)) }
        await starting.waitUntilWaiting()
        await model.handleShortcutEvent(.pressed(.pasteLast, at: pressTime))
        await starting.open()
        await press.value
        #expect(model.sessionState == .recording)
        await model.handleShortcutEvent(.pressed(.pasteLast, at: pressTime.addingTimeInterval(1)))
        let release = Task { await model.handleShortcutEvent(.released(.dictate, at: pressTime.addingTimeInterval(3))) }
        await stopping.waitUntilWaiting()
        await model.handleShortcutEvent(.pressed(.pasteLast, at: pressTime.addingTimeInterval(4)))
        await stopping.open()
        await release.value
        #expect(model.isIdle)
        await model.handleShortcutEvent(.pressed(.pasteLast, at: pressTime.addingTimeInterval(5)))

        expectNoDifference(log.entries, ["start", "stop", "paste words"])
    }

    @Test(arguments: DictationShortcut.allCases)
    func `a cancel press discards the recording in every state of the dictation shortcut, and a later release or abandon does nothing`(
        state: DictationShortcut
    ) async throws {
        let log = RecordingLog()
        let prompt = AsyncGate()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.floatingCapsuleClient.showCancelConfirmation = { await prompt.wait() }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        switch state {
        case .held:
            await model.pushToTalkKeyDown(at: pressTime)
        case .latched:
            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
        case .armedToStop:
            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
            await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(5))
        case .escapePromptShowing:
            await model.pushToTalkKeyDown(at: pressTime)
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
            #expect(keyPressed(.escape))
        case .startedByDeepLink:
            await model.handleDeepLink(.start)
        }
        expectNoDifference(model.sessionState, .recording)

        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(6)))
        expectNoDifference(log.entries, Self.discarded)
        expectNoDifference(model.sessionState, .idle)

        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(7))
        await model.pushToTalkAbandoned()
        #expect(!keyPressed(.character("y")))
        expectNoDifference(log.entries, Self.discarded)
        expectNoDifference(model.sessionState, .idle)
        await prompt.open()
    }

    @Test
    func `the Escape prompt confirmed with Y discards the recording the same way`() async throws {
        let log = RecordingLog()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))

        #expect(keyPressed(.escape))
        #expect(keyPressed(.character("y")))
        await waitUntil { model.isIdle }

        expectNoDifference(log.entries, Self.discarded)
    }

    @Test
    func `a cancel press while no recording runs, before or after one, does nothing`() async {
        let log = RecordingLog()
        let model = makeModelLoggingEveryEndStep(log: log)

        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime))
        await model.pushToTalkKeyDown(at: pressTime.addingTimeInterval(1))
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(4))
        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(5)))

        expectNoDifference(log.entries, ["start", "stop", "unduck", "transcribe", "paste words", "hide"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `a cancel press before capture has started belongs to an earlier recording, so the recording that starts keeps running`() async {
        let log = RecordingLog()
        let start = AsyncGate()
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.audioClient.startRecording = { _ in
                log.append("start")
                await start.wait()
            }
        }

        let pressing = Task { await model.pushToTalkKeyDown(at: pressTime) }
        await start.waitUntilWaiting()
        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime))
        await start.open()
        await pressing.value

        expectNoDifference(log.entries, ["start"])
        expectNoDifference(model.sessionState, .recording)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))
        expectNoDifference(log.entries, ["start", "stop", "unduck", "transcribe", "paste words", "hide"])
    }

    @Test
    func `a cancel press once capture runs and before the capsule shows discards the recording when the start finishes`() async {
        let log = RecordingLog()
        let capsule = AsyncGate()
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.floatingCapsuleClient.showRecording = { _, _ in await capsule.wait() }
        }

        let pressing = Task { await model.pushToTalkKeyDown(at: pressTime) }
        await capsule.waitUntilWaiting()
        expectNoDifference(model.sessionState, .recording)
        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime))
        await capsule.open()
        await pressing.value

        expectNoDifference(log.entries, Self.discarded)
        expectNoDifference(model.sessionState, .idle)
    }

    @Test
    func `a cancel press while the recording stops or its transcription runs does nothing, and the words are pasted`() async {
        let log = RecordingLog()
        let stopping = AsyncGate()
        let transcribing = AsyncGate()
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.audioClient.stopRecording = {
                log.append("stop")
                await stopping.wait()
                return FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            }
            $0.transcriptionClient.transcribe = { _, _, _ in
                log.append("transcribe")
                await transcribing.wait()
                return "words"
            }
        }
        await model.pushToTalkKeyDown(at: pressTime)

        let releasing = Task { await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3)) }
        await stopping.waitUntilWaiting()
        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(3.1)))
        await stopping.open()
        await transcribing.waitUntilWaiting()
        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(3.2)))
        await transcribing.open()
        await releasing.value

        expectNoDifference(log.entries, ["start", "stop", "unduck", "transcribe", "paste words", "hide"])
        expectNoDifference(model.sessionState, .idle)
    }

    @Test(arguments: [
        ([KeyPress](), KeyPress.escape, [
            chord(ModifierSet(option: .either), kVK_Escape),
            chord(ModifierSet(shift: .either, command: .either), kVK_Escape),
            chord(ModifierSet(function: true), kVK_Escape),
            .doubleTap(.key(.escape)),
        ]),
        ([], .control("x"), [chord(ModifierSet(control: .either), kVK_ANSI_X), chord(ModifierSet(control: .right, shift: .either), kVK_ANSI_X)]),
        ([.control("x")], .control("s"), [chord(ModifierSet(control: .either), kVK_ANSI_S), chord(ModifierSet(control: .left, shift: .either), kVK_ANSI_S)]),
    ])
    func `the key monitor takes each of these keys during a recording, and cancel refuses every trigger that the monitor reports as that key`(
        before: [KeyPress],
        key: KeyPress,
        triggers: [ShortcutTrigger]
    ) async throws {
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: RecordingLog()) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)

        for press in before { try #require(keyPressed(press)) }
        #expect(keyPressed(key))
        for trigger in triggers {
            #expect(ShortcutSettings().refusal(of: trigger, for: .cancel) == .usedDuringRecording, "\(trigger)")
        }
    }

    @Test(arguments: RecordingRun.allCases)
    func `a cancel shortcut is served from the moment capture runs until the recording ends, however the recording starts and ends`(
        run: RecordingRun
    ) async throws {
        let log = RecordingLog()
        let served = ServeLog()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: log) {
            served.record(&$0)
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            if run == .transcriptionFails {
                $0.continuousClock = ImmediateClock()
                $0.logClient.error = { _, _ in }
                $0.transcriptionClient.transcribe = { _, _, _ in throw NoAudio() }
            }
        }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(commandPeriod) }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.refreshPermissionStatusAsync()

        if run == .deepLinkStartsAndStops {
            await model.handleDeepLink(.start)
        } else {
            await model.pushToTalkKeyDown(at: pressTime)
        }
        expectNoDifference(served.entries.last, [.dictate: fnAlone, .cancel: commandPeriod])
        switch run {
        case .releaseTranscribes, .transcriptionFails:
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))
        case .cancelPress:
            await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(3)))
        case .abandonedPress:
            await model.pushToTalkAbandoned()
        case .escapeConfirmed:
            await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
            #expect(keyPressed(.escape))
            #expect(keyPressed(.character("y")))
            await waitUntil { model.sessionState != .recording }
        case .deepLinkStartsAndStops:
            await model.handleDeepLink(.stop)
        }

        #expect(model.sessionState != .recording)
        expectNoDifference(served.entries, [[.dictate: fnAlone], [.dictate: fnAlone, .cancel: commandPeriod], [.dictate: fnAlone]])
    }

    @Test
    func `a recording whose capture fails to start never serves the cancel shortcut`() async {
        let served = ServeLog()
        let model = makeRecordingModel(log: RecordingLog()) {
            served.record(&$0)
            $0.audioClient.startRecording = { _ in throw NoAudio() }
        }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(commandPeriod) }
        await model.refreshPermissionStatusAsync()

        await model.pushToTalkKeyDown(at: pressTime)

        #expect(model.sessionState == .idle)
        expectNoDifference(served.entries, [[.dictate: fnAlone]])
    }

    @Test
    func `while a recording runs, a permission poll serves the cancel shortcut again, and a recorder pauses it with the rest`() async {
        let served = ServeLog()
        let model = makeModelLoggingEveryEndStep(log: RecordingLog()) { served.record(&$0) }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(commandPeriod) }
        await model.refreshPermissionStatusAsync()

        await model.pushToTalkKeyDown(at: pressTime)
        model.serveShortcuts()
        model.suspendShortcuts().end()
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(3))

        let recording: [ShortcutAction: ShortcutTrigger] = [.dictate: fnAlone, .cancel: commandPeriod]
        expectNoDifference(served.entries, [[.dictate: fnAlone], recording, recording, [:], recording, [.dictate: fnAlone]])
    }

    @Test(arguments: [
        ShortcutTrigger.doubleTap(.key(.escape)),
        .chord(KeyChord(modifiers: ModifierSet(option: .either), key: .escape)),
        .chord(KeyChord(modifiers: ModifierSet(control: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_X))!)),
    ])
    func `a stored cancel trigger that its action refuses, such as Escape twice written by hand, is not served during a recording`(
        refused: ShortcutTrigger
    ) async {
        let served = ServeLog()
        let model = makeModelLoggingEveryEndStep(log: RecordingLog()) { served.record(&$0) }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(refused) }

        await model.pushToTalkKeyDown(at: pressTime)

        #expect(model.sessionState == .recording)
        expectNoDifference(Set(served.entries), [[.dictate: fnAlone]])
    }

    @Test
    func `a cancel shortcut set in Settings is stored, Onboarding's recorder sees and keeps it, and it is not served while no recording runs`() {
        let log = ServeLog()
        let model = makeModel(log.record)
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        model.beginOnboardingFlow()
        let onboarding = model.onboardingModel!
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }

        settings.storeShortcut(.on(optionSpace), for: .cancel)
        #expect(model.cancelRecordingShortcut == .on(optionSpace))
        #expect(onboarding.shortcutSettings.refusal(of: optionSpace, for: .dictate) == .alsoFires(.cancel))
        onboarding.storeShortcut(.on(.doubleTap(.function)), for: .dictate)

        #expect(settings.shortcutSettings.cancel == .on(optionSpace))
        expectNoDifference(log.entries, [[.dictate: fnAlone], [.dictate: .doubleTap(.function)]])
    }

    @Test(arguments: [ShortcutActivation.hold, .toggle])
    func `with dictation on Option-Space held or latched, Escape cancels through a cancel shortcut on Escape, once, and nothing is pasted`(
        activation: ShortcutActivation
    ) async throws {
        let log = RecordingLog()
        let rig = try makeModelOnLiveEngine(log: log)
        rig.model.$shortcutActivation.withLock { $0 = activation }
        rig.model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        rig.model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        rig.model.serveShortcuts()

        #expect(await rig.pressFiresHotKey(optionSpaceKeys))
        if activation == .toggle { #expect(await rig.releaseFiresHotKey(optionSpaceKeys)) }
        #expect(rig.model.sessionState == .recording)
        #expect(rig.system.registered == [optionSpaceKeys, escapeKeys])

        let optionHeld = activation == .hold
        try #require(await rig.pressFiresHotKey(HotKeyCombo(keyCode: kVK_Escape, modifiers: optionHeld ? optionKey : 0)) == !optionHeld)
        try #require(rig.keyPressed(.escape) == optionHeld)
        await waitUntil { log.entries.count > 1 }
        try #require(log.entries.starts(with: ["start", "cancel"]))
        if optionHeld { #expect(await rig.releaseFiresHotKey(optionSpaceKeys)) }
        await waitUntil { rig.model.isIdle }

        expectNoDifference(log.entries, Self.discarded)
        #expect(rig.system.registered == [optionSpaceKeys])
    }

    @Test
    func `with dictation on Option-Space held and no cancel shortcut, Escape asks, and Y discards the recording once`() async throws {
        let log = RecordingLog()
        let rig = try makeModelOnLiveEngine(log: log)
        rig.model.$shortcutActivation.withLock { $0 = .hold }
        rig.model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        rig.model.serveShortcuts()

        #expect(await rig.pressFiresHotKey(optionSpaceKeys))
        #expect(rig.system.registered == [optionSpaceKeys])
        #expect(!(await rig.pressFiresHotKey(HotKeyCombo(keyCode: kVK_Escape, modifiers: optionKey))))
        try #require(rig.keyPressed(.escape))
        await waitUntil { log.entries.contains("prompt") }
        try #require(rig.keyPressed(.character("y")))
        await waitUntil { rig.model.isIdle }
        #expect(await rig.releaseFiresHotKey(optionSpaceKeys))

        expectNoDifference(log.entries, ["start", "prompt", "cancel", "unduck", "hide"])
    }

    @Test(arguments: EscapeArrival.allCases)
    func `when the hot key and the key monitor both see one Escape, the recording is discarded once, whichever arrives while the other discards`(
        arrival: EscapeArrival
    ) async throws {
        let log = RecordingLog()
        let discarding = AsyncGate()
        let rig = try makeModelOnLiveEngine(log: log) {
            $0.audioClient.cancelRecording = {
                let isFirst = !log.entries.contains("cancel")
                log.append("cancel")
                if isFirst { await discarding.wait() }
            }
        }
        rig.model.$shortcutActivation.withLock { $0 = .toggle }
        rig.model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        rig.model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        rig.model.serveShortcuts()
        #expect(await rig.pressFiresHotKey(optionSpaceKeys))
        #expect(await rig.releaseFiresHotKey(optionSpaceKeys))

        var hotKeyFirst: Task<Bool, Never>?
        switch arrival {
        case .keyMonitorFirst:
            try #require(rig.keyPressed(.escape))
            await waitUntil { log.entries.count > 1 }
            try #require(log.entries == ["start", "cancel"])
            #expect(await rig.pressFiresHotKey(escapeKeys))
        case .hotKeyFirst:
            let handled = Mutex(false)
            hotKeyFirst = Task {
                defer { handled.withLock { $0 = true } }
                return await rig.pressFiresHotKey(escapeKeys)
            }
            await waitUntil { log.entries.count > 1 || handled.withLock { $0 } }
            try #require(log.entries == ["start", "cancel"])
            #expect(!rig.keyPressed(.escape))
        }
        expectNoDifference(log.entries, ["start", "cancel"])

        await discarding.open()
        if let hotKeyFirst { #expect(await hotKeyFirst.value) }
        await waitUntil { rig.model.isIdle }
        expectNoDifference(log.entries, Self.discarded)
    }

    @Test(arguments: EscapeAsks.allCases)
    func `Escape asks and Y cancels without a served cancel shortcut on Escape: none, another key, one refused or yielding, or one a recorder pauses`(
        setup: EscapeAsks
    ) async throws {
        let log = RecordingLog()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.floatingCapsuleClient.showCancelConfirmation = { log.append("prompt") }
        }
        switch setup {
        case .noCancelShortcut: break
        case .cancelOnAnotherKey: model.$cancelRecordingShortcut.withLock { $0 = .on(commandPeriod) }
        case .cancelRefusedByHand: model.$cancelRecordingShortcut.withLock { $0 = .on(optionEscape) }
        case .cancelYieldsToDictation:
            model.$pushToTalkShortcut.withLock { $0 = .on(.doubleTap(.key(.escape))) }
            model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        case .cancelPausedByRecorder: model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        }
        model.registerKeyboardMonitor()
        let keyPressed = try #require(keys.withLock { $0 })
        await model.pushToTalkKeyDown(at: pressTime)
        await model.pushToTalkKeyUp(at: pressTime.addingTimeInterval(0.1))
        let pause = setup == .cancelPausedByRecorder ? model.suspendShortcuts() : nil

        try #require(keyPressed(.escape))
        await waitUntil { log.entries.count > 1 }
        try #require(log.entries == ["start", "prompt"])
        #expect(keyPressed(.character("y")))
        await waitUntil { model.isIdle }
        pause?.end()

        expectNoDifference(log.entries, ["start", "prompt", "cancel", "unduck", "hide"])
    }

    @Test(arguments: [ShortcutActivation.toggle, .hold])
    func `with dictation on Option-Escape and cancel on Escape stored by hand, cancel gives way, and Escape during the dictation asks as with no cancel shortcut`(
        activation: ShortcutActivation
    ) async throws {
        func dictate(beside cancel: ShortcutSetting) async throws -> (log: [String], state: AppModel.SessionState) {
            let log = RecordingLog()
            let rig = try makeModelOnLiveEngine(log: log)
            rig.model.$shortcutActivation.withLock { $0 = activation }
            rig.model.$pushToTalkShortcut.withLock { $0 = .on(optionEscape) }
            rig.model.$cancelRecordingShortcut.withLock { $0 = cancel }
            rig.model.serveShortcuts()

            try #require(await rig.pressEscape(holding: optionKey) == .hotKey)
            if activation == .toggle {
                #expect(await rig.releaseFiresHotKey(optionEscapeKeys))
                try #require(await rig.pressEscape(holding: optionKey) == .keyMonitor)
            } else {
                try #require(rig.keyPressed(.escape))
            }
            #expect(rig.system.registered == [optionEscapeKeys])
            await waitUntil { log.entries.count > 1 }
            if activation == .hold { #expect(await rig.releaseFiresHotKey(optionEscapeKeys)) }
            return (log.entries, rig.model.sessionState)
        }

        let withCancel = try await dictate(beside: .on(.escape))
        let withoutCancel = try await dictate(beside: .off)

        expectNoDifference(withCancel.log, withoutCancel.log)
        expectNoDifference(withCancel.log, ["start", "prompt"])
        #expect(withCancel.state == .recording)
    }

    @Test(arguments: [0, shiftKey])
    func `while the prompt shows and the cancel shortcut on Escape is served again, Escape discards the recording, with or without a modifier held`(
        modifiers: Int
    ) async throws {
        let log = RecordingLog()
        let rig = try makeModelOnLiveEngine(log: log)
        rig.model.$shortcutActivation.withLock { $0 = .toggle }
        rig.model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        rig.model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        rig.model.serveShortcuts()
        #expect(await rig.pressFiresHotKey(optionSpaceKeys))
        #expect(await rig.releaseFiresHotKey(optionSpaceKeys))
        let recorder = rig.model.suspendShortcuts()
        try #require(rig.keyPressed(.escape))
        await waitUntil { log.entries.count > 1 }
        recorder.end()
        try #require(log.entries == ["start", "prompt"])
        try #require(rig.system.registered == [optionSpaceKeys, escapeKeys])

        try #require(await rig.pressEscape(holding: modifiers) != .frontApp)
        await waitUntil { rig.model.isIdle }

        expectNoDifference(log.entries, ["start", "prompt", "cancel", "unduck", "hide"])
    }

    @Test
    func `a shortcut recorded in Settings gets its line at the first tick after the engine answers for it, and no other line before`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [.dictate: .hotKeyRefused], globeKeyAction: .showEmojiAndSymbols))
        let model = makeModel(clock: clock, facts: facts)
        model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .hotKeyRefused)

        let recording = settings.suspendShortcuts()
        settings.storeShortcut(.on(fnAlone), for: .dictate)
        #expect(settings.shortcutNotices[.dictate] == nil)

        recording.end()
        #expect(facts.value.served == [.dictate: fnAlone])
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == nil)

        facts.withValue { $0.health = [.dictate: .needsPermission] }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .needsAccessibility)

        let nextRecording = settings.suspendShortcuts()
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == nil)

        nextRecording.end()
        watching.cancel()
        await watching.value
    }

    @Test
    func `Settings says nothing about Accessibility for a lone modifier that the engine serves with Input Monitoring`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [.dictate: .needsPermission]))
        let model = makeModel(clock: clock, facts: facts)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .needsAccessibility)

        facts.withValue { $0.health = [.dictate: .live] }
        await nextRead(of: facts, on: clock)

        #expect(!settings.accessibilityAuthorized)
        #expect(settings.shortcutNotices[.dictate] == nil)
        watching.cancel()
        await watching.value
    }

    @Test
    func `a stored shortcut that dictation does not accept has no line, even while the engine still answers for the one served before`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [.dictate: .needsPermission]))
        let model = makeModel(clock: clock, facts: facts)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .needsAccessibility)

        model.$pushToTalkShortcut.withLock { $0 = .on(aAlone) }
        await nextRead(of: facts, on: clock)

        #expect(settings.shortcutNotices[.dictate] == nil)
        watching.cancel()
        await watching.value
    }

    @Test
    func `while Settings watches, the notice follows the facts each second, and nothing is read after it stops`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [.dictate: .live], isSecureInputEnabled: true))
        let model = makeModel(clock: clock, facts: facts)
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }

        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .secureInputHidesOtherKeys)

        facts.withValue {
            $0.isSecureInputEnabled = false
            $0.globeKeyAction = .showEmojiAndSymbols
        }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .fnShowsEmoji)

        facts.withValue { $0.health = [.dictate: .notListening] }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices[.dictate] == .notListening)

        watching.cancel()
        await watching.value
        let reads = facts.value.reads
        facts.withValue { $0.health = [.dictate: .live] }
        await clock.advance(by: .seconds(5))

        #expect(facts.value.reads == reads)
        #expect(settings.shortcutNotices[.dictate] == .notListening)
    }

    @Test
    func `each recorder in Settings gets its own line, and paste says while dictation's shortcut keeps its own off`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [:]))
        let model = makeModel(clock: clock, facts: facts)
        model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        model.$pasteLastTranscriptionShortcut.withLock { $0 = .on(optionSpace) }
        model.serveShortcuts()
        facts.withValue { $0.health = [.dictate: .live] }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [.pasteLast: .yields(to: .dictate)])

        settings.storeShortcut(.on(fnAlone), for: .dictate)
        #expect(facts.value.served == [.dictate: fnAlone, .pasteLast: optionSpace])
        #expect(settings.shortcutNotices.isEmpty)

        facts.withValue {
            $0.health = [.dictate: .live, .pasteLast: .needsPermission]
            $0.isSecureInputEnabled = true
        }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [.dictate: .secureInputHidesOtherKeys, .pasteLast: .needsAccessibility])
        watching.cancel()
        await watching.value
    }

    @Test
    func `the cancel recorder has no line while no recording runs, the engine's line while one runs, and says when its shortcut yields`() async {
        let clock = TestClock()
        let facts = LockIsolated(ShortcutFactsSource(health: [:]))
        let model = makeRecordingModel(log: RecordingLog()) { fake(facts, clock: clock, in: &$0) }
        model.$pushToTalkShortcut.withLock { $0 = .on(fnAlone) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(.escape) }
        model.serveShortcuts()
        facts.withValue { $0.health = [.dictate: .needsPermission] }
        let settings = withDependencies(from: model) { SettingsViewModel(appModel: model) }
        let watching = Task { await settings.watchShortcutNotices() }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [.dictate: .needsAccessibility])

        await model.pushToTalkKeyDown(at: pressTime)
        #expect(facts.value.served == [.dictate: fnAlone, .cancel: .escape])
        facts.withValue { $0.health = [.dictate: .live, .cancel: .hotKeyRefused] }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [.cancel: .hotKeyRefused])

        await model.handleShortcutEvent(.pressed(.cancel, at: pressTime.addingTimeInterval(1)))
        #expect(facts.value.served == [.dictate: fnAlone])
        facts.withValue { $0.health = [.dictate: .live] }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [:])

        model.$pushToTalkShortcut.withLock { $0 = .on(optionSpace) }
        model.$cancelRecordingShortcut.withLock { $0 = .on(optionSpace) }
        await nextRead(of: facts, on: clock)
        #expect(settings.shortcutNotices == [.cancel: .yields(to: .dictate)])
        watching.cancel()
        await watching.value
    }

    @Test
    func `Onboarding goes on only with a shortcut that dictation accepts`() {
        let model = makeModel { _ in }
        model.beginOnboardingFlow()
        let onboarding = model.onboardingModel!
        onboarding.currentPage = .shortcut

        onboarding.storeShortcut(.off, for: .dictate)
        #expect(onboarding.primaryDisabled)
        onboarding.storeShortcut(ShortcutSetting(rawValue: #"{"kind":"chord","key":0}"#)!, for: .dictate)
        #expect(onboarding.primaryDisabled)
        onboarding.storeShortcut(.on(fnAlone), for: .dictate)
        #expect(!onboarding.primaryDisabled)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        while !condition(), !Task.isCancelled { await Task.yield() }
    }

    /// A test clock resumes only the sleeps that started before it moves, so it moves again until Settings has read.
    private func nextRead(of facts: LockIsolated<ShortcutFactsSource>, on clock: TestClock<Duration>) async {
        let reads = facts.value.reads
        while facts.value.reads == reads, !Task.isCancelled {
            await clock.advance(by: .seconds(1))
        }
    }

    private func makeModel(clock: TestClock<Duration>, facts: LockIsolated<ShortcutFactsSource>) -> AppModel {
        makeModel { fake(facts, clock: clock, in: &$0) }
    }

    private func fake(_ facts: LockIsolated<ShortcutFactsSource>, clock: TestClock<Duration>, in dependencies: inout DependencyValues) {
        dependencies.continuousClock = clock
        dependencies.shortcutClient.serve = { triggers, _ in
            facts.withValue {
                $0.served = triggers
                $0.health = [:]
            }
        }
        dependencies.shortcutClient.health = { facts.value.health }
        dependencies.shortcutClient.isSecureInputEnabled = {
            facts.withValue {
                $0.reads += 1
                return $0.isSecureInputEnabled
            }
        }
        dependencies.shortcutClient.globeKeyAction = { facts.value.globeKeyAction }
    }

    private func makeRecordingModel(
        log: RecordingLog,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> AppModel {
        makeModel {
            $0.continuousClock = ImmediateClock()
            $0.audioClient.startRecording = { _ in log.append("start") }
            $0.audioClient.isRecording = { true }
            $0.audioClient.stopRecording = {
                log.append("stop")
                return FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            }
            $0.audioClient.cancelRecording = { log.append("cancel") }
            $0.systemContextClient.focusedApp = { nil }
            $0.transcriptionClient.audioDurationSeconds = { _ in 1 }
            $0.transcriptionClient.transcribe = { _, _, _ in "" }
            $0.historyClient.persistArtifacts = { _ in nil }
            $0.historyClient.appendEntry = { $0.currentDays }
            configure(&$0)
        }
    }

    private func makeMeasuredRecordingModel(
        log: RecordingLog,
        recorded: TimeInterval,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> AppModel {
        makeRecordingModel(log: log) {
            $0.transcriptionClient.audioDurationSeconds = { _ in recorded }
            $0.transcriptionClient.transcribe = { _, _, _ in
                log.append("transcribe")
                return ""
            }
            $0.historyClient.persistArtifacts = { _ in
                log.append("history")
                return nil
            }
            $0.playbackDuckingClient.stopDucking = { log.append("unduck") }
            $0.floatingCapsuleClient.showError = { _ in log.append("error") }
            $0.floatingCapsuleClient.hide = { log.append("hide") }
            configure(&$0)
        }
    }

    enum DictationShortcut: CaseIterable {
        case held, latched, armedToStop, escapePromptShowing, startedByDeepLink
    }

    enum EscapeArrival: CaseIterable {
        case keyMonitorFirst, hotKeyFirst
    }

    enum EscapeAsks: CaseIterable {
        case noCancelShortcut, cancelOnAnotherKey, cancelRefusedByHand, cancelYieldsToDictation, cancelPausedByRecorder
    }

    enum RecordingRun: CaseIterable {
        case releaseTranscribes, cancelPress, abandonedPress, escapeConfirmed, deepLinkStartsAndStops, transcriptionFails
    }

    private static let discarded = ["start", "cancel", "unduck", "hide"]

    private func makeModelOnLiveEngine(log: RecordingLog, _ configure: (inout DependencyValues) -> Void = { _ in }) throws -> ModelOnLiveEngine {
        let system = FakeSystem()
        let engine = LiveShortcutEngine(registerHotKey: system.register, makeEventTap: system.makeEventTap)
        let events = engine.events()
        let keys = Mutex<KeyPressHandler?>(nil)
        let model = makeModelLoggingEveryEndStep(log: log) {
            $0.keyboardClient.start = { handler in keys.withLock { $0 = handler } }
            $0.shortcutClient.serve = { engine.serve($0, accessibilityGranted: $1) }
            $0.floatingCapsuleClient.showCancelConfirmation = { log.append("prompt") }
            configure(&$0)
        }
        model.registerKeyboardMonitor()
        return ModelOnLiveEngine(model: model, system: system, events: events, keyPressed: try #require(keys.withLock { $0 }))
    }

    private func makeModelLoggingEveryEndStep(log: RecordingLog, _ configure: (inout DependencyValues) -> Void = { _ in }) -> AppModel {
        makeRecordingModel(log: log) {
            $0.continuousClock = TestClock()
            $0.transcriptionClient.prepareModelIfNeeded = { _ in }
            $0.transcriptionClient.transcribe = { _, _, _ in
                log.append("transcribe")
                return "words"
            }
            $0.pasteClient.paste = { text, _ in
                log.append("paste \(text)")
                return .pasted
            }
            $0.playbackDuckingClient.stopDucking = { log.append("unduck") }
            $0.floatingCapsuleClient.hide = { log.append("hide") }
            configure(&$0)
        }
    }

    private func makeDeepLinkRecordingModel(log: RecordingLog) -> AppModel {
        makeRecordingModel(log: log) {
            $0.continuousClock = TestClock()
            $0.transcriptionClient.prepareModelIfNeeded = { _ in }
            $0.transcriptionClient.transcribe = { _, _, _ in "words" }
            $0.pasteClient.paste = { text, _ in
                log.append("paste \(text)")
                return .pasted
            }
        }
    }

    private func makeModel(_ configure: (inout DependencyValues) -> Void) -> AppModel {
        withDependencies {
            $0.uuid = .incrementing
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.logClient.debug = { _, _ in }
            $0.soundClient.play = { _ in }
            $0.downloadClient.modelDirectoryURL = { _ in FileManager.default.temporaryDirectory }
            configure(&$0)
        } operation: {
            let model = AppModel()
            model.$hasCompletedSetup.withLock { $0 = true }
            return model
        }
    }
}

private let pressTime = Date(timeIntervalSince1970: 0)

private struct NoAudio: Error {}

private struct ShortcutFactsSource {
    var served: [ShortcutAction: ShortcutTrigger] = [:]
    var health: [ShortcutAction: ShortcutHealth]
    var isSecureInputEnabled = false
    var globeKeyAction: GlobeKeyAction?
    var reads = 0
}

private let fnAlone = ShortcutTrigger.chord(SingleKey.function.chord)
private let space = KeyCode(rawValue: UInt16(kVK_Space))!
private let optionSpace = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: space))
private let aAlone = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(), key: KeyCode(rawValue: UInt16(kVK_ANSI_A))!))
private let optionEscape = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(option: .either), key: .escape))
private let optionSpaceKeys = HotKeyCombo(keyCode: kVK_Space, modifiers: optionKey)
private let escapeKeys = HotKeyCombo(keyCode: kVK_Escape, modifiers: 0)
private let optionEscapeKeys = HotKeyCombo(keyCode: kVK_Escape, modifiers: optionKey)
private let commandPeriod = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(command: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_Period))!))
private let commandShiftV = ShortcutTrigger.chord(KeyChord(modifiers: ModifierSet(shift: .either, command: .either), key: KeyCode(rawValue: UInt16(kVK_ANSI_V))!))
private func chord(_ modifiers: ModifierSet, _ keyCode: Int) -> ShortcutTrigger {
    .chord(KeyChord(modifiers: modifiers, key: KeyCode(rawValue: UInt16(keyCode))!))
}

private let storageKey: [ShortcutAction: String] = [
    .dictate: "push_to_talk_shortcut",
    .pasteLast: "paste_last_transcription_shortcut",
    .cancel: "cancel_recording_shortcut",
]

enum ShortcutScreen: CaseIterable {
    case settings
    case onboarding
}

@MainActor
private final class ModelOnLiveEngine {
    enum EscapeRoute {
        case keyMonitor, hotKey, frontApp
    }

    let model: AppModel
    let system: FakeSystem
    let keyPressed: KeyPressHandler
    private var events: AsyncStream<ShortcutEvent>.Iterator

    init(model: AppModel, system: FakeSystem, events: AsyncStream<ShortcutEvent>, keyPressed: @escaping KeyPressHandler) {
        self.model = model
        self.system = system
        self.events = events.makeAsyncIterator()
        self.keyPressed = keyPressed
    }

    func pressFiresHotKey(_ keys: HotKeyCombo) async -> Bool {
        guard system.registered.contains(keys) else { return false }
        system.keyDown(keys)
        await handNextEvent()
        return true
    }

    func releaseFiresHotKey(_ keys: HotKeyCombo) async -> Bool {
        guard system.registered.contains(keys) else { return false }
        system.keyUp(keys)
        await handNextEvent()
        return true
    }

    func pressEscape(holding modifiers: Int) async -> EscapeRoute {
        if keyPressed(.escape) { return .keyMonitor }
        return await pressFiresHotKey(HotKeyCombo(keyCode: kVK_Escape, modifiers: modifiers)) ? .hotKey : .frontApp
    }

    private func handNextEvent() async {
        var iterator = events
        let event = await iterator.next(isolation: #isolation)
        events = iterator
        if let event { await model.handleShortcutEvent(event) }
    }
}

private struct Served: Equatable, Sendable {
    var triggers: [ShortcutAction: ShortcutTrigger]
    var accessibilityGranted: Bool

    init(_ triggers: [ShortcutAction: ShortcutTrigger], _ accessibilityGranted: Bool) {
        self.triggers = triggers
        self.accessibilityGranted = accessibilityGranted
    }
}

private typealias RecordingLog = Log<String>
private typealias ServeLog = Log<[ShortcutAction: ShortcutTrigger]>

private extension Log<[ShortcutAction: ShortcutTrigger]> {
    func record(_ dependencies: inout DependencyValues) {
        dependencies.shortcutClient.serve = { triggers, _ in self.append(triggers) }
    }
}

private final class Log<Entry: Sendable>: Sendable {
    private let storage = Mutex<[Entry]>([])

    var entries: [Entry] { storage.withLock { $0 } }

    func append(_ entry: Entry) {
        storage.withLock { $0.append(entry) }
    }
}
