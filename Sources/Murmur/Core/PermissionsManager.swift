import Cocoa
import AVFoundation
import Speech
import ApplicationServices
import Combine

@MainActor
public final class PermissionsManager: ObservableObject {
    public static let shared = PermissionsManager()

    @Published public private(set) var microphoneGranted: Bool = false
    @Published public private(set) var accessibilityGranted: Bool = false
    @Published public private(set) var speechRecognitionGranted: Bool = false

    private var pollTimer: Timer?

    public var allCorePermissionsGranted: Bool {
        microphoneGranted && accessibilityGranted
    }

    public init() {
        refresh()
        if !allCorePermissionsGranted {
            startPolling()
        }
    }

    /// Deterministic initializer for SwiftUI previews and automated UI snapshots without TCC polling.
    public init(previewGranted: Bool) {
        self.microphoneGranted = previewGranted
        self.accessibilityGranted = previewGranted
        self.speechRecognitionGranted = previewGranted
    }

    public func refresh() {
        microphoneGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityGranted = AXIsProcessTrusted()
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        speechRecognitionGranted = (speechStatus == .authorized || speechStatus == .notDetermined)

        if allCorePermissionsGranted {
            stopPolling()
        } else if pollTimer == nil {
            startPolling()
        }
    }

    public func requestMicrophone() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        refresh()
        return granted
    }

    public func requestSpeechRecognition() async -> Bool {
        let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { auth in
                continuation.resume(returning: auth)
            }
        }
        refresh()
        return status == .authorized
    }

    public func promptAccessibility() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options)
        openAccessibilitySettings()
        refresh()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startPolling() {
        stopPolling()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
