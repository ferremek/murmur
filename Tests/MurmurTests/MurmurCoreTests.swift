import XCTest
import CoreAudio
@testable import MurmurCore

final class MurmurCoreTests: XCTestCase {

    // MARK: - HotkeyStateMachine Tests

    func testHoldToTalkFlow() {
        let sm = HotkeyStateMachine(holdThreshold: 0.28, doubleTapWindow: 0.34)

        XCTAssertEqual(sm.triggerDown(at: 1.0), [.startRecordingHold])
        XCTAssertEqual(sm.triggerUp(at: 1.8), [.finishRecording])
        XCTAssertEqual(sm.mode, .idle)
    }

    func testDoubleTapHandsFreeFlow() {
        let sm = HotkeyStateMachine(holdThreshold: 0.28, doubleTapWindow: 0.34)

        XCTAssertEqual(sm.triggerDown(at: 1.00), [.startRecordingHold])
        XCTAssertEqual(sm.triggerUp(at: 1.12), [])
        XCTAssertEqual(sm.mode, .awaitingSecondTap(firstUpTime: 1.12))

        XCTAssertEqual(sm.triggerDown(at: 1.28), [.lockHandsFree])
        XCTAssertEqual(sm.mode, .handsFree(waitingForSecondTapRelease: true))

        XCTAssertEqual(sm.triggerUp(at: 1.36), [])
        XCTAssertEqual(sm.mode, .handsFree(waitingForSecondTapRelease: false))

        XCTAssertEqual(sm.triggerDown(at: 6.50), [.finishRecording])
        XCTAssertEqual(sm.mode, .idle)
    }

    func testSingleAccidentalQuickTapCancelsOnTimeout() {
        let sm = HotkeyStateMachine(holdThreshold: 0.28, doubleTapWindow: 0.34)

        XCTAssertEqual(sm.triggerDown(at: 2.00), [.startRecordingHold])
        XCTAssertEqual(sm.triggerUp(at: 2.10), [])
        XCTAssertEqual(sm.secondTapWindowExpired(at: 2.45), [.cancelRecording])
        XCTAssertEqual(sm.mode, .idle)
    }

    func testComboKeyWhileHoldingFnCancelsCleanly() {
        let sm = HotkeyStateMachine(holdThreshold: 0.28, doubleTapWindow: 0.34)

        XCTAssertEqual(sm.triggerDown(at: 3.00), [.startRecordingHold])
        XCTAssertEqual(sm.otherKeyPressed(), [.cancelRecording])
        XCTAssertEqual(sm.triggerUp(at: 3.60), [.cancelRecording])
        XCTAssertEqual(sm.mode, .idle)
    }

    func testTriggerKeyMatchesFnAndGlobeKeyCodes() {
        XCTAssertTrue(TriggerKeyKind.fnKey.matches(keyCode: 63))
        XCTAssertTrue(TriggerKeyKind.fnKey.matches(keyCode: 179))
        XCTAssertFalse(TriggerKeyKind.fnKey.matches(keyCode: 61))

        XCTAssertTrue(TriggerKeyKind.rightOption.matches(keyCode: 61))
        XCTAssertFalse(TriggerKeyKind.rightOption.matches(keyCode: 63))

        XCTAssertTrue(TriggerKeyKind.rightCommand.matches(keyCode: 54))
        XCTAssertFalse(TriggerKeyKind.rightCommand.matches(keyCode: 63))
    }

    func testAvoidsBluetoothHeadsetMicToPreserveA2DPMusicQuality() {
        let btHeadset = AudioInputDevice(id: "bt-xm3", deviceID: 10, name: "WH-1000XM3", transportType: kAudioDeviceTransportTypeBluetooth)
        let builtIn = AudioInputDevice(id: "builtin-mic", deviceID: 20, name: "MacBook Pro microfoon", transportType: kAudioDeviceTransportTypeBuiltIn)
        let teamsVirtual = AudioInputDevice(id: "teams", deviceID: 30, name: "Microsoft Teams Audio", transportType: kAudioDeviceTransportTypeVirtual)
        let iphoneContinuity = AudioInputDevice(id: "iphone", deviceID: 40, name: "iPhone Mic", transportType: 0)
        let usbMic = AudioInputDevice(id: "usb-mic", deviceID: 50, name: "Shure MV7", transportType: kAudioDeviceTransportTypeUSB)

        // Default is BT headset -> routes to Built-in mic (never virtual/continuity)
        let resolvedBuiltIn = AudioInputDevice.resolveInputDevice(
            from: [iphoneContinuity, btHeadset, builtIn, teamsVirtual],
            defaultDeviceID: btHeadset.deviceID,
            preferredUID: "",
            avoidBluetoothHeadset: true
        )
        XCTAssertEqual(resolvedBuiltIn?.id, "builtin-mic")

        // Wired USB mic connected -> prefers USB mic over built-in when avoiding BT
        let resolvedUSB = AudioInputDevice.resolveInputDevice(
            from: [btHeadset, builtIn, usbMic],
            defaultDeviceID: btHeadset.deviceID,
            preferredUID: "",
            avoidBluetoothHeadset: true
        )
        XCTAssertEqual(resolvedUSB?.id, "usb-mic")

        // User explicitly picked BT headset in Settings -> honors explicit selection
        let explicitBT = AudioInputDevice.resolveInputDevice(
            from: [btHeadset, builtIn],
            defaultDeviceID: btHeadset.deviceID,
            preferredUID: "bt-xm3",
            avoidBluetoothHeadset: true
        )
        XCTAssertEqual(explicitBT?.id, "bt-xm3")

        // Toggle disabled -> leaves System Default untouched
        let keepDefault = AudioInputDevice.resolveInputDevice(
            from: [btHeadset, builtIn],
            defaultDeviceID: btHeadset.deviceID,
            preferredUID: "",
            avoidBluetoothHeadset: false
        )
        XCTAssertNil(keepDefault)
    }

    // MARK: - TextPostProcessor Tests

    func testFillerWordRemovalStuttersAndCapitalization() {
        let processor = TextPostProcessor()
        let result = processor.process(
            "um, uh, hello world, I I think the the app is, er, awesome.",
            removeFillerWords: true,
            smartCapitalization: true,
            snippets: []
        )
        XCTAssertEqual(result, "Hello world, I think the app is, awesome.")
    }

    func testSpokenFormattingCommands() {
        let processor = TextPostProcessor()
        let result = processor.process(
            "send this Tuesday scratch that send this Wednesday new line thanks",
            removeFillerWords: true,
            smartCapitalization: true,
            snippets: [],
            spokenCommands: true
        )
        XCTAssertEqual(result, "Send this Wednesday\nthanks")
    }

    func testSmartLeadingSpacePreventsGluedSentences() {
        let processor = TextPostProcessor()
        // Cursor right after a period or letter -> prepend space
        XCTAssertEqual(
            processor.applySmartLeadingSpace(to: "Can you explain?", characterBeforeCursor: ".", assumeFollowingPreviousWord: false),
            " Can you explain?"
        )
        XCTAssertEqual(
            processor.applySmartLeadingSpace(to: "on-device", characterBeforeCursor: "t", assumeFollowingPreviousWord: false),
            " on-device"
        )
        // Cursor already after a space or open paren -> no double space
        XCTAssertEqual(
            processor.applySmartLeadingSpace(to: "Hello", characterBeforeCursor: " ", assumeFollowingPreviousWord: false),
            "Hello"
        )
        XCTAssertEqual(
            processor.applySmartLeadingSpace(to: "Hello", characterBeforeCursor: "(", assumeFollowingPreviousWord: false),
            "Hello"
        )
        // Terminal consecutive dictation fallback (AXValue unreadable)
        XCTAssertEqual(
            processor.applySmartLeadingSpace(to: "Next sentence.", characterBeforeCursor: nil, assumeFollowingPreviousWord: true),
            " Next sentence."
        )
    }

    func testSnippetExpansionCaseInsensitive() {
        let processor = TextPostProcessor()
        let snippets = [
            VoiceSnippet(trigger: "my email", expansion: "founder@murmur.app"),
            VoiceSnippet(trigger: "shrug emoji", expansion: "¯\\_(ツ)_/¯")
        ]
        let result = processor.process(
            "reach me at My Email anytime shrug emoji",
            removeFillerWords: true,
            smartCapitalization: true,
            snippets: snippets
        )
        XCTAssertEqual(result, "Reach me at founder@murmur.app anytime ¯\\_(ツ)_/¯")
    }

    func testPreservesWordsContainingFillerSubstrings() {
        let processor = TextPostProcessor()
        let result = processor.process(
            "The umbrella museum summer drummer runs smoothly.",
            removeFillerWords: true,
            smartCapitalization: true,
            snippets: []
        )
        XCTAssertEqual(result, "The umbrella museum summer drummer runs smoothly.")
    }

    func testAppToneModeClassification() {
        XCTAssertEqual(FocusedInputDetector.classifyMode(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", windowTitle: nil), .terminal)
        XCTAssertEqual(FocusedInputDetector.classifyMode(bundleID: "com.todesktop.230313mzl4w4u92", appName: "Cursor", windowTitle: "cart.astro"), .coding)
        XCTAssertEqual(FocusedInputDetector.classifyMode(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", windowTitle: nil), .chat)
        XCTAssertEqual(FocusedInputDetector.classifyMode(bundleID: "com.apple.mail", appName: "Mail", windowTitle: nil), .writing)
    }

    // MARK: - WAVEncoder Tests

    func testWAVHeaderIntegrity() {
        let pcm = Data(repeating: 0x01, count: 3200)
        let wav = WAVEncoder.encode(pcm16MonoData: pcm, sampleRate: 16_000)

        XCTAssertEqual(wav.count, 44 + 3200)
        XCTAssertEqual(String(data: wav[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav[8..<12], encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav[12..<16], encoding: .ascii), "fmt ")
        XCTAssertEqual(String(data: wav[36..<40], encoding: .ascii), "data")
    }

    // MARK: - Stats Tests

    func testStatsCalculation() {
        let now = Date()
        let r1 = DictationRecord(
            text: "Hello world from Murmur",
            timestamp: now,
            durationSeconds: 2.0,
            latencyMs: 80,
            engine: .parakeetLocal,
            targetAppName: "Cursor",
            insertedDirectly: true
        )
        let r2 = DictationRecord(
            text: "This is another quick test sentence here",
            timestamp: now,
            durationSeconds: 3.0,
            latencyMs: 120,
            engine: .appleDictation,
            targetAppName: nil,
            insertedDirectly: false
        )
        let stats = MurmurStats.compute(from: [r1, r2], now: now)
        XCTAssertEqual(stats.totalWords, 11)
        XCTAssertEqual(stats.totalDictations, 2)
        XCTAssertEqual(stats.averageLatencyMs, 100)
        XCTAssertEqual(stats.wordsToday, 11)
        XCTAssertGreaterThan(stats.estimatedMinutesSaved, 0)
    }
}
