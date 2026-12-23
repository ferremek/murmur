import Cocoa
import ApplicationServices

public struct FocusedInputContext: Sendable {
    public let hasActiveInput: Bool
    public let appName: String?
    public let bundleIdentifier: String?
    public let role: String?
    public let appMode: AppToneMode
    public let windowTitle: String?
    public let characterBeforeCursor: Character?
    public let surroundingTextBeforeCursor: String?

    public init(
        hasActiveInput: Bool,
        appName: String?,
        bundleIdentifier: String?,
        role: String?,
        appMode: AppToneMode = .general,
        windowTitle: String? = nil,
        characterBeforeCursor: Character? = nil,
        surroundingTextBeforeCursor: String? = nil
    ) {
        self.hasActiveInput = hasActiveInput
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.role = role
        self.appMode = appMode
        self.windowTitle = windowTitle
        self.characterBeforeCursor = characterBeforeCursor
        self.surroundingTextBeforeCursor = surroundingTextBeforeCursor
    }
}

/// Inspects the macOS Accessibility hierarchy to determine:
/// 1. Whether the cursor is in an active editable text input (or if Murmur should open the Copy Pop-up)
/// 2. Which app mode is active (coding, terminal, chat, writing, general)
/// 3. Active window title (e.g., current file/project name) and text immediately before the cursor
public enum FocusedInputDetector {
    private static let editableRoles: Set<String> = [
        kAXTextFieldRole as String,
        kAXTextAreaRole as String,
        kAXComboBoxRole as String,
        "AXSearchField",
        "AXSecureTextField"
    ]

    private static let nonEditableRoles: Set<String> = [
        kAXApplicationRole as String,
        kAXWindowRole as String,
        kAXButtonRole as String,
        kAXCheckBoxRole as String,
        kAXRadioButtonRole as String,
        kAXPopUpButtonRole as String,
        kAXMenuRole as String,
        kAXMenuBarRole as String,
        kAXMenuItemRole as String,
        kAXToolbarRole as String,
        kAXImageRole as String,
        kAXSliderRole as String,
        kAXTabGroupRole as String,
        "AXIcon",
        "AXDesktop",
        "AXList",
        "AXOutline",
        "AXBrowser",
        "AXTable"
    ]

    private static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "co.zeit.hyper"
    ]

    private static let codingBundleIDs: Set<String> = [
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.apple.dt.Xcode",
        "dev.zed.Zed",
        "com.exafunction.windsurf",
        "com.jetbrains.intellij",
        "com.jetbrains.WebStorm",
        "com.jetbrains.pycharm"
    ]

    private static let chatBundleIDs: Set<String> = [
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.apple.MobileSMS",
        "net.whatsapp.WhatsApp",
        "ru.keepcoder.Telegram",
        "com.linear"
    ]

    private static let writingBundleIDs: Set<String> = [
        "com.apple.mail",
        "com.apple.Notes",
        "notion.id",
        "com.superhuman.Electron",
        "md.obsidian",
        "com.lukilabs.lukiapp", // Craft
        "com.mimestream.Mimestream",
        "com.apple.iWork.Pages"
    ]

    public static func detect() -> FocusedInputContext {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let appName = frontApp?.localizedName
        let bundleID = frontApp?.bundleIdentifier
        let windowTitle = focusedWindowTitle(for: frontApp)
        let mode = classifyMode(bundleID: bundleID, appName: appName, windowTitle: windowTitle)

        guard AXIsProcessTrusted() else {
            return FocusedInputContext(
                hasActiveInput: false,
                appName: appName,
                bundleIdentifier: bundleID,
                role: nil,
                appMode: mode,
                windowTitle: windowTitle
            )
        }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedObj
        )

        if focusStatus != .success || focusedObj == nil {
            if let bundleID, terminalBundleIDs.contains(bundleID), hasFocusedWindow(for: frontApp) {
                return FocusedInputContext(
                    hasActiveInput: true,
                    appName: appName,
                    bundleIdentifier: bundleID,
                    role: "TerminalWindow",
                    appMode: .terminal,
                    windowTitle: windowTitle
                )
            }
            return FocusedInputContext(
                hasActiveInput: false,
                appName: appName,
                bundleIdentifier: bundleID,
                role: nil,
                appMode: mode,
                windowTitle: windowTitle
            )
        }

        let element = focusedObj as! AXUIElement
        let role = copyStringAttribute(element, attribute: kAXRoleAttribute)

        if let bundleID, terminalBundleIDs.contains(bundleID) {
            if role == nil || !nonEditableRoles.contains(role!) || role == kAXWindowRole as String {
                return FocusedInputContext(
                    hasActiveInput: true,
                    appName: appName,
                    bundleIdentifier: bundleID,
                    role: role ?? "Terminal",
                    appMode: .terminal,
                    windowTitle: windowTitle
                )
            }
        }

        if isElementEditable(element, role: role) {
            let (beforeChar, surrounding) = extractCursorContext(from: element)
            return FocusedInputContext(
                hasActiveInput: true,
                appName: appName,
                bundleIdentifier: bundleID,
                role: role,
                appMode: mode,
                windowTitle: windowTitle,
                characterBeforeCursor: beforeChar,
                surroundingTextBeforeCursor: surrounding
            )
        }

        var current: AXUIElement? = element
        for _ in 0..<3 {
            guard let el = current, let parent = copyElementAttribute(el, attribute: kAXParentAttribute) else {
                break
            }
            let parentRole = copyStringAttribute(parent, attribute: kAXRoleAttribute)
            if copyBoolAttribute(parent, attribute: "AXEditable") == true {
                let (beforeChar, surrounding) = extractCursorContext(from: parent)
                return FocusedInputContext(
                    hasActiveInput: true,
                    appName: appName,
                    bundleIdentifier: bundleID,
                    role: parentRole ?? role,
                    appMode: mode,
                    windowTitle: windowTitle,
                    characterBeforeCursor: beforeChar,
                    surroundingTextBeforeCursor: surrounding
                )
            }
            if let parentRole, editableRoles.contains(parentRole), isElementEditable(parent, role: parentRole) {
                let (beforeChar, surrounding) = extractCursorContext(from: parent)
                return FocusedInputContext(
                    hasActiveInput: true,
                    appName: appName,
                    bundleIdentifier: bundleID,
                    role: parentRole,
                    appMode: mode,
                    windowTitle: windowTitle,
                    characterBeforeCursor: beforeChar,
                    surroundingTextBeforeCursor: surrounding
                )
            }
            current = parent
        }

        return FocusedInputContext(
            hasActiveInput: false,
            appName: appName,
            bundleIdentifier: bundleID,
            role: role,
            appMode: mode,
            windowTitle: windowTitle
        )
    }

    public static func classifyMode(bundleID: String?, appName: String?, windowTitle: String?) -> AppToneMode {
        if let bundleID {
            if terminalBundleIDs.contains(bundleID) { return .terminal }
            if codingBundleIDs.contains(bundleID) { return .coding }
            if chatBundleIDs.contains(bundleID) { return .chat }
            if writingBundleIDs.contains(bundleID) { return .writing }
        }
        let combined = "\(appName ?? "") \(windowTitle ?? "")".lowercased()
        if combined.contains("gmail") || combined.contains("mail") || combined.contains("notion") || combined.contains("google docs") || combined.contains("linear") {
            return .writing
        }
        if combined.contains("slack") || combined.contains("discord") || combined.contains("whatsapp") || combined.contains("messages") {
            return .chat
        }
        if combined.contains("github") || combined.contains("cursor") || combined.contains("xcode") || combined.contains("vs code") {
            return .coding
        }
        return .general
    }

    // MARK: - Cursor Surrounding Text Extraction

    private static func extractCursorContext(from element: AXUIElement) -> (Character?, String?) {
        guard let fullValue = copyStringAttribute(element, attribute: kAXValueAttribute),
              !fullValue.isEmpty else {
            return (nil, nil)
        }

        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let axVal = rangeRef,
           CFGetTypeID(axVal) == AXValueGetTypeID() {
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(axVal as! AXValue, .cfRange, &cfRange), cfRange.location > 0 {
                let ns = fullValue as NSString
                let loc = min(cfRange.location, ns.length)
                let sliceStart = max(0, loc - 180)
                let slice = ns.substring(with: NSRange(location: sliceStart, length: loc - sliceStart))
                return (slice.last, slice)
            } else if cfRange.location == 0 {
                return (nil, "")
            }
        }

        // Fallback: if AXSelectedTextRange isn't exposed, inspect end of value only for short inputs
        if fullValue.count <= 400 {
            let tail = String(fullValue.suffix(180))
            return (tail.last, tail)
        }
        return (nil, nil)
    }

    private static func focusedWindowTitle(for app: NSRunningApplication?) -> String? {
        guard let pid = app?.processIdentifier, AXIsProcessTrusted() else { return nil }
        let appEl = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let win = winRef else {
            return nil
        }
        return copyStringAttribute(win as! AXUIElement, attribute: kAXTitleAttribute)
    }

    private static func isElementEditable(_ element: AXUIElement, role: String?) -> Bool {
        if let editable = copyBoolAttribute(element, attribute: "AXEditable") {
            return editable
        }

        if let role, nonEditableRoles.contains(role) {
            return false
        }

        if let role, editableRoles.contains(role) {
            if isAttributeSettable(element, attribute: kAXValueAttribute) ||
               isAttributeSettable(element, attribute: kAXSelectedTextAttribute) {
                return true
            }
            if copyBoolAttribute(element, attribute: kAXEnabledAttribute) != false {
                if hasAttribute(element, attribute: kAXSelectedTextRangeAttribute) ||
                   hasAttribute(element, attribute: "AXInsertionPointLineNumber") {
                    return true
                }
            }
            return false
        }

        if isAttributeSettable(element, attribute: kAXSelectedTextAttribute) {
            return true
        }
        if role == "AXWebArea" || role == kAXGroupRole as String || role == kAXStaticTextRole as String {
            if isAttributeSettable(element, attribute: kAXValueAttribute) {
                return true
            }
            if let roleDesc = copyStringAttribute(element, attribute: kAXRoleDescriptionAttribute)?.lowercased(),
               roleDesc.contains("text") || roleDesc.contains("editor") || roleDesc.contains("input") {
                if hasAttribute(element, attribute: kAXSelectedTextRangeAttribute) {
                    return true
                }
            }
        }

        return false
    }

    private static func hasFocusedWindow(for app: NSRunningApplication?) -> Bool {
        guard let pid = app?.processIdentifier else { return false }
        let appEl = AXUIElementCreateApplication(pid)
        var win: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &win)
        return status == .success && win != nil
    }

    private static func copyStringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func copyBoolAttribute(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        if let num = value as? NSNumber {
            return num.boolValue
        }
        return nil
    }

    private static func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let ref = value else {
            return nil
        }
        return (ref as! AXUIElement)
    }

    private static func hasAttribute(_ element: AXUIElement, attribute: String) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success && value != nil
    }

    private static func isAttributeSettable(_ element: AXUIElement, attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        let status = AXUIElementIsAttributeSettable(element, attribute as CFString, &settable)
        return status == .success && settable.boolValue
    }
}
