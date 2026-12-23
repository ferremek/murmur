import Cocoa
import SwiftUI
import Combine
import MurmurCore

/// Borderless floating panel for the top menu bar card so it floats cleanly below the menu bar
/// with true rounded corners, crisp shadow, and never clips its header.
private final class MenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@main
@MainActor
final class MurmurAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var menuBarPanel: MenuBarPanel!
    private var menuBarHosting: NSHostingView<MenuBarPopoverView>!
    private var outsideClickMonitor: Any?
    private var localKeyMonitor: Any?

    private var dashboardWindow: NSWindow?
    private var floatingPillController: FloatingPillController!

    private let controller = MurmurController.shared
    private let dashboardTabModel = DashboardTabRouter()
    private var cancellables = Set<AnyCancellable>()

    static func main() {
        let app = NSApplication.shared
        let delegate = MurmurAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lives cleanly in the top menu bar; Dock icon appears only when the Dashboard window is open
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()
        floatingPillController = FloatingPillController(controller: controller)
        controller.startMonitoring()

        bindStatusIconUpdates()

        // Show onboarding/studio window on first launch or when permissions aren't granted yet
        if !controller.settings.hasCompletedOnboarding || !controller.permissions.allCorePermissionsGranted {
            openDashboard(tab: .home)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openDashboard(tab: .home)
        }
        return true
    }

    // MARK: - Top Menu Bar Item & Detached Floating Card

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = drawMenuBarWaveformIcon(active: false)
            button.imagePosition = .imageOnly
            button.toolTip = "Murmur — Hold Fn to talk, double-tap Fn for hands-free"
            button.action = #selector(toggleMenuBarCard(_:))
            button.target = self
        }

        let cardView = MenuBarPopoverView(
            controller: controller,
            settings: controller.settings,
            history: controller.history,
            permissions: controller.permissions,
            onOpenDashboard: { [weak self] in
                self?.closeMenuBarCard()
                self?.openDashboard(tab: .home)
            },
            onOpenSettings: { [weak self] in
                self?.closeMenuBarCard()
                self?.openDashboard(tab: .settings)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        menuBarHosting = NSHostingView(rootView: cardView)
        menuBarHosting.wantsLayer = true
        menuBarHosting.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 350, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.contentView = menuBarHosting
        panel.delegate = self

        menuBarPanel = panel

        // Keep panel sized cleanly if history or permissions change while visible
        controller.history.$records
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                if self?.menuBarPanel.isVisible == true {
                    self?.layoutMenuBarCard()
                }
            }
            .store(in: &cancellables)
    }

    @objc private func toggleMenuBarCard(_ sender: Any?) {
        if menuBarPanel.isVisible {
            closeMenuBarCard()
        } else {
            openMenuBarCard()
        }
    }

    private func openMenuBarCard() {
        controller.permissions.refresh()
        layoutMenuBarCard()

        // Smooth subtle drop-in animation
        let finalFrame = menuBarPanel.frame
        var startFrame = finalFrame
        startFrame.origin.y += 6
        menuBarPanel.setFrame(startFrame, display: false)
        menuBarPanel.alphaValue = 0
        menuBarPanel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            menuBarPanel.animator().alphaValue = 1
            menuBarPanel.animator().setFrame(finalFrame, display: true)
        }

        installDismissMonitors()
    }

    private func closeMenuBarCard() {
        removeDismissMonitors()
        guard menuBarPanel.isVisible else { return }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            menuBarPanel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.menuBarPanel.orderOut(nil)
            }
        })
    }

    private func layoutMenuBarCard() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }

        menuBarHosting.layoutSubtreeIfNeeded()
        let fitSize = menuBarHosting.fittingSize
        let width = max(350, fitSize.width)
        let height = max(240, fitSize.height)

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)

        let screen = buttonWindow.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Centered cleanly beneath the menu bar icon with an 8pt visual gap (shadow padding is 12pt inside)
        var x = buttonRectOnScreen.midX - (width / 2)
        let minX = visibleFrame.minX + 4
        let maxX = visibleFrame.maxX - width - 4
        x = max(minX, min(maxX, x))

        // Top of the visible card sits ~8pt below the menu bar (accounting for 12pt outer shadow padding)
        let y = buttonRectOnScreen.minY - height + 4

        menuBarPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.closeMenuBarCard()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, self?.menuBarPanel.isVisible == true {
                self?.closeMenuBarCard()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = outsideClickMonitor {
            NSEvent.removeMonitor(m)
            outsideClickMonitor = nil
        }
        if let k = localKeyMonitor {
            NSEvent.removeMonitor(k)
            localKeyMonitor = nil
        }
    }

    private func bindStatusIconUpdates() {
        controller.$hudState
            .map(\.isListening)
            .removeDuplicates()
            .sink { [weak self] isListening in
                guard let self, let button = self.statusItem.button else { return }
                button.image = self.drawMenuBarWaveformIcon(active: isListening)
            }
            .store(in: &cancellables)
    }

    /// Renders a razor-sharp 5-bar Murmur waveform icon for the macOS top menu bar.
    /// Uses template rendering when idle (auto-adapts to light/dark menu bars) and glowing coral when recording.
    private func drawMenuBarWaveformIcon(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let heights: [CGFloat] = [5.5, 11.0, 14.5, 10.0, 5.0]
            let barWidth: CGFloat = 2.0
            let spacing: CGFloat = 1.6
            let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * spacing
            let startX = (rect.width - totalWidth) / 2.0

            let fillColor: NSColor = active
                ? NSColor(red: 1.0, green: 0.36, blue: 0.24, alpha: 1.0)
                : NSColor.labelColor

            fillColor.setFill()

            for (index, h) in heights.enumerated() {
                let x = startX + CGFloat(index) * (barWidth + spacing)
                let y = (rect.height - h) / 2.0
                let barRect = NSRect(x: x, y: y, width: barWidth, height: h)
                let path = NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2)
                path.fill()
            }
            return true
        }
        image.isTemplate = !active
        return image
    }

    // MARK: - Companion Studio Window

    private func openDashboard(tab: DashboardTab) {
        dashboardTabModel.selectedTab = tab
        NSApp.setActivationPolicy(.regular)

        if let existing = dashboardWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = DashboardContainerView(
            controller: controller,
            router: dashboardTabModel
        )
        let hosting = NSHostingController(rootView: rootView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Murmur"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(red: 0.055, green: 0.058, blue: 0.072, alpha: 1.0)
        window.contentViewController = hosting
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)

        self.dashboardWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === dashboardWindow {
            // Return smoothly to pure menu bar presence when studio window closes
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === menuBarPanel {
            closeMenuBarCard()
        }
    }
}

@MainActor
private final class DashboardTabRouter: ObservableObject {
    @Published var selectedTab: DashboardTab = .home
}

private struct DashboardContainerView: View {
    @ObservedObject var controller: MurmurController
    @ObservedObject var router: DashboardTabRouter

    var body: some View {
        DashboardView(
            controller: controller,
            settings: controller.settings,
            history: controller.history,
            permissions: controller.permissions,
            selectedTab: $router.selectedTab
        )
    }
}
