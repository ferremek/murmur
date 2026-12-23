import Cocoa
import Carbon.HIToolbox

@MainActor
public final class HotkeyMonitor {
    public var onAction: ((HotkeyStateMachine.Action) -> Void)?
    public var onEscapePressed: (() -> Void)?

    public var triggerKey: TriggerKeyKind = .fnKey {
        didSet {
            reset()
        }
    }

    private let stateMachine = HotkeyStateMachine(holdThreshold: 0.26, doubleTapWindow: 0.42)
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var secondTapTimer: Timer?
    private var healthTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var sessionActiveObserver: NSObjectProtocol?
    private var isTriggerCurrentlyDown = false
    private var usingEventTap = false

    public init() {}

    public func start() {
        stop()
        if installEventTap() {
            usingEventTap = true
            startEventTapWatchdog()
        } else {
            usingEventTap = false
            installNSEventFallback()
        }
        installWakeObserver()
    }

    public func stop() {
        secondTapTimer?.invalidate()
        secondTapTimer = nil
        healthTimer?.invalidate()
        healthTimer = nil

        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if let obs = sessionActiveObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            sessionActiveObserver = nil
        }

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        eventTap = nil
        runLoopSource = nil

        if let gm = globalMonitor {
            NSEvent.removeMonitor(gm)
            globalMonitor = nil
        }
        if let lm = localMonitor {
            NSEvent.removeMonitor(lm)
            localMonitor = nil
        }
        isTriggerCurrentlyDown = false
        stateMachine.forceReset()
    }

    public func reset() {
        secondTapTimer?.invalidate()
        secondTapTimer = nil
        isTriggerCurrentlyDown = false
        stateMachine.forceReset()
    }

    /// Re-attempts upgrading from fallback NSEvent monitors to a full CGEventTap once Accessibility is granted.
    public func refreshPermissionsIfNeeded() {
        if !usingEventTap && AXIsProcessTrusted() {
            start()
        }
    }

    // MARK: - Wake & Watchdog Resilience (Prevents Fn Going Dead After Sleep / Timeout)

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Re-create event tap cleanly after macOS wakes from sleep
                self?.start()
            }
        }
        sessionActiveObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Re-create event tap cleanly after screen unlock / session switch
                self?.start()
            }
        }
    }

    private func startEventTapWatchdog() {
        healthTimer?.invalidate()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let tap = self.eventTap {
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        CGEvent.tapEnable(tap: tap, enable: true)
                        if !CGEvent.tapIsEnabled(tap: tap) {
                            self.start()
                        }
                    }
                } else if AXIsProcessTrusted() {
                    self.start()
                }
            }
        }
    }

    // MARK: - CGEventTap (Primary, Lowest Latency)

    private func installEventTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handleCGEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    private func handleCGEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if type == .flagsChanged {
            handleFlagsChanged(keyCode: keyCode, cgFlags: flags)
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            if keyCode == UInt16(kVK_Escape) {
                if stateMachine.mode != .idle {
                    stateMachine.forceReset()
                    secondTapTimer?.invalidate()
                    secondTapTimer = nil
                    isTriggerCurrentlyDown = false
                    dispatch([.cancelRecording])
                    return nil
                } else {
                    DispatchQueue.main.async { [weak self] in
                        self?.onEscapePressed?()
                    }
                }
            } else if isTriggerCurrentlyDown && !triggerKey.matches(keyCode: keyCode) {
                // Another key pressed while holding Fn (e.g. Fn+Delete, Fn+Arrow, Fn+F1):
                // Cancel dictation so macOS shortcut works undisturbed.
                let actions = stateMachine.otherKeyPressed()
                dispatch(actions)
            }
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: - NSEvent Fallback (Works even before Accessibility is toggled)

    private func installNSEventFallback() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            Task { @MainActor in
                self?.handleNSEvent(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            self?.handleNSEvent(event)
            return event
        }
    }

    private func handleNSEvent(_ event: NSEvent) {
        if event.type == .flagsChanged {
            let cgFlags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            handleFlagsChanged(keyCode: event.keyCode, cgFlags: cgFlags)
        } else if event.type == .keyDown {
            if event.keyCode == UInt16(kVK_Escape) {
                if stateMachine.mode != .idle {
                    stateMachine.forceReset()
                    secondTapTimer?.invalidate()
                    secondTapTimer = nil
                    isTriggerCurrentlyDown = false
                    onAction?(.cancelRecording)
                } else {
                    onEscapePressed?()
                }
            } else if isTriggerCurrentlyDown && !triggerKey.matches(keyCode: event.keyCode) {
                let actions = stateMachine.otherKeyPressed()
                dispatch(actions)
            }
        }
    }

    // MARK: - Self-Healing Modifier Decoding

    private func handleFlagsChanged(keyCode: UInt16, cgFlags: CGEventFlags) {
        let now = ProcessInfo.processInfo.systemUptime
        let isDown = isTriggerFlagActive(cgFlags, for: triggerKey)

        // Self-heal: if trigger was believed DOWN, and ANY flagsChanged shows the trigger flag is now OFF,
        // process the UP transition even if keyCode differed (e.g. mixed modifier release).
        if isTriggerCurrentlyDown && !isDown {
            isTriggerCurrentlyDown = false
            let actions = stateMachine.triggerUp(at: now)
            dispatch(actions)
            if case .awaitingSecondTap = stateMachine.mode {
                scheduleSecondTapExpiry()
            }
            return
        }

        guard triggerKey.matches(keyCode: keyCode) else { return }

        let conflictingModifiers: CGEventFlags
        switch triggerKey {
        case .fnKey:
            conflictingModifiers = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        case .rightOption:
            conflictingModifiers = [.maskCommand, .maskControl, .maskShift]
        case .rightCommand:
            conflictingModifiers = [.maskControl, .maskAlternate, .maskShift]
        }

        if isDown {
            // Self-heal: if we somehow missed a prior UP event, reset before handling fresh press
            if isTriggerCurrentlyDown && stateMachine.mode == .idle {
                isTriggerCurrentlyDown = false
            }
            guard !isTriggerCurrentlyDown else { return }
            if !cgFlags.intersection(conflictingModifiers).isEmpty {
                return
            }
            isTriggerCurrentlyDown = true
            secondTapTimer?.invalidate()
            secondTapTimer = nil
            let actions = stateMachine.triggerDown(at: now)
            dispatch(actions)
        } else if isTriggerCurrentlyDown {
            isTriggerCurrentlyDown = false
            let actions = stateMachine.triggerUp(at: now)
            dispatch(actions)

            if case .awaitingSecondTap = stateMachine.mode {
                scheduleSecondTapExpiry()
            }
        }
    }

    private func isTriggerFlagActive(_ flags: CGEventFlags, for kind: TriggerKeyKind) -> Bool {
        switch kind {
        case .fnKey:
            return flags.contains(.maskSecondaryFn)
        case .rightOption:
            return flags.contains(.maskAlternate)
        case .rightCommand:
            return flags.contains(.maskCommand)
        }
    }

    private func scheduleSecondTapExpiry() {
        secondTapTimer?.invalidate()
        let delay = stateMachine.doubleTapWindow
        secondTapTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let actions = self.stateMachine.secondTapWindowExpired(at: now)
                self.dispatch(actions)
            }
        }
    }

    private func dispatch(_ actions: [HotkeyStateMachine.Action]) {
        guard !actions.isEmpty else { return }
        // Always yield off the CGEventTap callback so AX/TCC/Audio work never triggers tapDisabledByTimeout
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for action in actions {
                self.onAction?(action)
            }
        }
    }
}
