import Foundation

/// Pure, deterministic state machine for Fn (or chosen trigger modifier) hold-to-talk
/// and double-tap hands-free dictation. Fully unit-testable without OS event hooks.
public final class HotkeyStateMachine {
    public enum Mode: Equatable {
        case idle
        case holding(downTime: TimeInterval, comboPressed: Bool)
        case awaitingSecondTap(firstUpTime: TimeInterval)
        case handsFree(waitingForSecondTapRelease: Bool)
    }

    public enum Action: Equatable {
        case startRecordingHold
        case lockHandsFree
        case finishRecording
        case cancelRecording
    }

    /// Minimum hold duration to treat a press+release as a deliberate hold-to-talk rather than a quick tap.
    public let holdThreshold: TimeInterval
    /// Maximum gap between first tap release and second tap press to activate hands-free lock.
    public let doubleTapWindow: TimeInterval

    public private(set) var mode: Mode = .idle

    public init(holdThreshold: TimeInterval = 0.28, doubleTapWindow: TimeInterval = 0.34) {
        self.holdThreshold = holdThreshold
        self.doubleTapWindow = doubleTapWindow
    }

    public func triggerDown(at now: TimeInterval) -> [Action] {
        switch mode {
        case .idle:
            mode = .holding(downTime: now, comboPressed: false)
            return [.startRecordingHold]

        case .awaitingSecondTap(let firstUpTime):
            if now - firstUpTime <= doubleTapWindow {
                // Second tap arrived in time -> lock into Hands-Free mode!
                // Recording is already running seamlessly from the first tap.
                mode = .handsFree(waitingForSecondTapRelease: true)
                return [.lockHandsFree]
            } else {
                // Window expired; treat as a fresh press.
                mode = .holding(downTime: now, comboPressed: false)
                return [.startRecordingHold]
            }

        case .handsFree(let waitingForRelease):
            if waitingForRelease {
                return []
            }
            // User tapped trigger key again to stop hands-free dictation!
            mode = .idle
            return [.finishRecording]

        case .holding:
            // Ignore key-repeat down events while already holding.
            return []
        }
    }

    public func triggerUp(at now: TimeInterval) -> [Action] {
        switch mode {
        case .holding(let downTime, let comboPressed):
            if comboPressed {
                mode = .idle
                return [.cancelRecording]
            }
            let elapsed = now - downTime
            if elapsed >= holdThreshold {
                mode = .idle
                return [.finishRecording]
            } else {
                // Short tap: wait briefly for a potential second tap (double-tap hands-free).
                // Keep recording seamlessly so no first syllable is lost if they double-tap.
                mode = .awaitingSecondTap(firstUpTime: now)
                return []
            }

        case .handsFree(let waitingForRelease):
            if waitingForRelease {
                mode = .handsFree(waitingForSecondTapRelease: false)
            }
            return []

        case .idle, .awaitingSecondTap:
            return []
        }
    }

    /// Called when the double-tap window timer expires after a single short tap.
    public func secondTapWindowExpired(at now: TimeInterval) -> [Action] {
        guard case .awaitingSecondTap(let firstUpTime) = mode else { return [] }
        if now - firstUpTime >= doubleTapWindow - 0.005 {
            mode = .idle
            return [.cancelRecording]
        }
        return []
    }

    /// Called when another non-trigger key is pressed while holding the trigger key (e.g., Fn+Delete or Fn+F1).
    public func otherKeyPressed() -> [Action] {
        switch mode {
        case .holding(let downTime, _):
            mode = .holding(downTime: downTime, comboPressed: true)
            return [.cancelRecording]
        default:
            return []
        }
    }

    /// Called when Escape is pressed or user clicks Stop/Cancel in the UI.
    public func forceReset() {
        mode = .idle
    }
}
