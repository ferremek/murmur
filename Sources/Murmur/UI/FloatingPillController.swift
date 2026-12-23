import Cocoa
import SwiftUI
import Combine
import ApplicationServices

/// Custom borderless non-activating panel so the floating voice pill NEVER steals keyboard focus
/// from the user's active text field while recording, yet supports clicks on Done/Cancel/Copy!
private final class NonActivatingHUDPanel: NSPanel {
    var allowsKeyWindow: Bool = false

    override var canBecomeKey: Bool { allowsKeyWindow }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class FloatingPillController {
    private let panel: NonActivatingHUDPanel
    private let controller: MurmurController
    private var cancellables = Set<AnyCancellable>()

    private let panelWidth: CGFloat = 460
    private let panelHeight: CGFloat = 310

    public init(controller: MurmurController) {
        self.controller = controller

        let frame = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        let panel = NonActivatingHUDPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false

        let hosting = NSHostingView(rootView: FloatingPillView(controller: controller, settings: controller.settings))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        self.panel = panel
        bindState()
    }

    private func bindState() {
        controller.$hudState
            .sink { [weak self] state in
                self?.updatePanelVisibility(for: state)
            }
            .store(in: &cancellables)
    }

    private func updatePanelVisibility(for state: MurmurHUDState) {
        if state.isVisible {
            positionBottomCenterOnActiveScreen()
            panel.allowsKeyWindow = state.isPopup
            panel.ignoresMouseEvents = (state == .listeningHold || state == .transcribing)

            if !panel.isVisible {
                panel.alphaValue = 0
            }
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            guard panel.isVisible else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, !self.controller.hudState.isVisible else { return }
                    self.panel.orderOut(nil)
                }
            })
        }
    }

    /// Always places the floating pill on the screen where the user is actually typing:
    /// 1. Screen containing the frontmost app's focused window (even if the mouse is parked on another monitor!)
    /// 2. Fallback: screen containing the mouse cursor
    /// 3. Fallback: NSScreen.main / primary screen
    private func positionBottomCenterOnActiveScreen() {
        let activeScreen = screenForFocusedWindow()
            ?? screenForMouse()
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = activeScreen else { return }
        let visible = screen.visibleFrame
        let x = visible.midX - (panelWidth / 2)
        let y = visible.minY + 10
        panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
    }

    private func screenForFocusedWindow() -> NSScreen? {
        guard AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let primaryScreen = NSScreen.screens.first else {
            return nil
        }

        let appEl = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let win = winRef else {
            return nil
        }
        let winEl = win as! AXUIElement

        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(winEl, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(winEl, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }

        var axPos = CGPoint.zero
        var axSize = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &axPos),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &axSize),
              axSize.width > 0, axSize.height > 0 else {
            return nil
        }

        // Convert macOS Accessibility top-left origin to AppKit bottom-left origin
        let primaryMaxY = primaryScreen.frame.maxY
        let centerX = axPos.x + (axSize.width / 2)
        let centerY = primaryMaxY - (axPos.y + (axSize.height / 2))
        let windowCenter = NSPoint(x: centerX, y: centerY)

        if let match = NSScreen.screens.first(where: { NSMouseInRect(windowCenter, $0.frame, false) }) {
            return match
        }

        // Fallback: screen with largest intersection with the focused window rect
        let appKitRect = NSRect(
            x: axPos.x,
            y: primaryMaxY - axPos.y - axSize.height,
            width: axSize.width,
            height: axSize.height
        )
        return NSScreen.screens.max(by: { a, b in
            let areaA = a.frame.intersection(appKitRect)
            let areaB = b.frame.intersection(appKitRect)
            return (areaA.width * areaA.height) < (areaB.width * areaB.height)
        })
    }

    private func screenForMouse() -> NSScreen? {
        let mouseLoc = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
    }
}
